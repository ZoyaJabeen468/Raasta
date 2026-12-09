import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import '../models/hazard_type.dart';
import '../models/vehicle_observation.dart';
import 'hazard_detector.dart';

class YoloPreProcessResult {
  const YoloPreProcessResult({
    required this.flatIn,
    required this.frameW,
    required this.frameH,
    required this.roiOffsetY,
    required this.gain,
    required this.padX,
    required this.padY,
    this.meanLuma = -1,
    this.gamma = 1.0,
  });
  final Float32List flatIn;
  final int frameW;
  final int frameH;
  final int roiOffsetY;
  final double gain;
  final double padX;
  final double padY;

  /// T5: average brightness (0-255) of the area the model saw, -1 if not
  /// measured, and the night boost used (1.0 = no change).
  final double meanLuma;
  final double gamma;
}

/// T5 night boost: brightens dark frames before the model sees them.
///
/// Frames at or above [targetLuma] are left alone. Darker frames get a gamma
/// curve that lifts their average toward [targetLuma]; it lifts shadows more
/// than lights, so street lamps and sky do not wash out. The boost grows
/// smoothly as the frame gets darker (no on/off flicker at dusk) and stops at
/// [minGamma] so a near-black frame does not turn into noise.
class NightBoost {
  NightBoost._();

  /// Average brightness (0-255) at which the boost switches off.
  static const targetLuma = 90.0;

  /// Strongest curve allowed (smaller = brighter).
  static const minGamma = 0.45;

  /// Sample every [sampleStep]th pixel in each direction when measuring.
  static const sampleStep = 8;

  /// Gamma for a frame whose average brightness is [meanLuma] (0-255).
  /// 1.0 means no change.
  static double gammaFor(double meanLuma) {
    if (meanLuma >= targetLuma) return 1.0;
    final m = meanLuma.clamp(1.0, 254.0) / 255.0;
    final g = math.log(targetLuma / 255.0) / math.log(m);
    return g.clamp(minGamma, 1.0);
  }

  /// 256-entry brightness table for [gamma], or null when [gamma] is 1.0.
  static Uint8List? tableFor(double gamma) {
    if (gamma >= 0.999) return null;
    final t = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      t[i] = (255.0 * math.pow(i / 255.0, gamma)).round().clamp(0, 255);
    }
    return t;
  }
}

class YoloPostProcessData {
  const YoloPostProcessData({
    required this.output,
    required this.outShape,
    required this.frameW,
    required this.frameH,
    required this.roiOffsetY,
    required this.gain,
    required this.padX,
    required this.padY,
    required this.inputSize,
  });
  final Float32List output;
  final List<int> outShape;
  final int frameW;
  final int frameH;
  final int roiOffsetY;
  final double gain;
  final double padX;
  final double padY;
  final int inputSize;
}

class YoloPostProcessResult {
  const YoloPostProcessResult({
    required this.hits,
    required this.peakScore,
    required this.peakLabel,
    this.peakFate = '-',
    this.vehicles = const [],
    this.hasVehicleClasses = false,
  });
  final List<HazardDetection> hits;

  /// M6: vehicle boxes with facing. Empty on the 11-class model.
  final List<VehicleObservation> vehicles;

  /// True when the loaded model has the Pass 6 vehicle classes (11-18).
  final bool hasVehicleClasses;
  final double peakScore;
  final String peakLabel;

  /// What happened to the top-scoring box: `kept`, or the filter that
  /// dropped it. Debug overlay only.
  final String peakFate;
}

class _RawParseResult {
  const _RawParseResult(
    this.dets,
    this.peakScore,
    this.peakLabel, [
    this.peakFate = '-',
    this.vehicles = const [],
    this.riderBikes = const [],
  ]);
  final List<_Det> dets;
  final List<_VehicleDet> vehicles;

  /// Weak two- / three-wheeler boxes, used only to tell riders from
  /// pedestrians (never sent to M6).
  final List<_VehicleDet> riderBikes;
  final double peakScore;
  final String peakLabel;
  final String peakFate;
}

class YoloM2Interpreter {
  YoloM2Interpreter();

  static const assetPath = 'assets/models/raasta_m2_m5.tflite';

  /// Hazard classes 0-10 (M2 road + M5 life). Same ids in every export.
  static const numClasses = 11;

  /// Pass 6 export: 11 hazards + 8 vehicle type x facing classes (M6).
  static const vehicleModelClasses = 19;

  /// Pass 7 export: Pass 6 + one general `animal` class (id 19) for night
  /// animals whose kind is not labelled. Read as an unsure animal ("Animal").
  static const animalModelClasses = 20;
  static const genericAnimalClass = 19;

  /// Off: Pass 7's general animal class did not learn (see the parser).
  static const readGenericAnimal = false;

  /// Pass 8 export: Pass 7 + `rider` (id 20), a person on a two-wheeler.
  /// Riders are never alerted and hide any `person` box on top of them
  /// (Pass 6/7 found Karachi motorbikes at 0.21 at best, so the bike-box
  /// rider check alone could not work).
  static const riderModelClasses = 21;
  static const riderClass = 20;
  static const riderThreshold = 0.35;

  /// Head widths we can read: Pass 7, Pass 6, Pass 5, legacy 8-class.
  static const supportedClassCounts = {
    riderModelClasses,
    animalModelClasses,
    vehicleModelClasses,
    numClasses,
    8,
  };

  /// Pass 6 and Pass 7 carry the M6 vehicle classes 11-18.
  static bool _carriesVehicles(int? classCount) =>
      classCount == vehicleModelClasses ||
      classCount == animalModelClasses ||
      classCount == riderModelClasses;

  /// Vehicle boxes below this are not sent to M6. The flow estimator has its
  /// own, stricter gate.
  static const vehicleThreshold = 0.40;

  /// Same vehicle seen as both front and rear: keep the stronger box.
  static const vehicleIouThreshold = 0.50;

  static const confThreshold = 0.42;
  /// Same as pothole. 0.50 was dropping real painted breakers (0.43–0.49).
  static const speedBumpThreshold = 0.42;
  /// Pass 6 crack mAP50 is 0.31 at 416, so weak crack boxes are mostly noise:
  /// the old 0.34 gate gave "Crack" at 36–58% on smooth road in the video
  /// test (2026-12-01). No small-box discount for cracks either.
  static const crackThreshold = 0.45;
  static const personThreshold = 0.40;

  /// Was 0.58: real cows at 0.41–0.46, a horse at 0.57 and a dog at 0.43
  /// were all dropped in the video test (Pass 6 at 416 scores lower).
  static const animalThreshold = 0.45;
  static const iouThreshold = 0.45;

  /// A2: summed animal scores at one spot this high mean "an animal is
  /// there" even when no single kind passes on its own.
  static const animalSumThreshold = 0.55;

  /// A3: below this the top kind is a guess, so it is called "Animal".
  static const animalSureType = 0.60;

  /// Confidence for an animal box, and whether its kind is uncertain.
  /// [best] is the top animal class score, [sum] all animal class scores.
  static ({double score, bool unsure}) animalScore(double best, double sum) {
    if (best < animalSumThreshold && sum >= animalSumThreshold) {
      return (score: math.min(sum, 0.95), unsure: true);
    }
    return (score: best, unsure: best < animalSureType);
  }

  /// Top share of the upright frame the model never sees: sky and treetops
  /// (T2 / B5). The road part then fills more of the model input, so far
  /// hazards look about a third bigger. Boxes are mapped back to the full
  /// frame through `roiOffsetY`.
  static const roadTopCut = 0.35;

  /// Lower share of the frame that is scanned.
  static const lowerRoiFraction = 1.0 - roadTopCut;
  /// Crowd / large puddle boxes used to die at 0.28.
  static const maxBoxAreaFraction = 0.42;
  static const minBoxAreaFraction = 0.00055;

  static bool isAnimal(HazardType type) {
    return type == HazardType.cow ||
        type == HazardType.buffalo ||
        type == HazardType.dog ||
        type == HazardType.cat ||
        type == HazardType.horse ||
        type == HazardType.donkey ||
        type == HazardType.goat;
  }

  // ---- False-alarm rules (phone video test, 2026-12-01) ----

  /// A person box bigger than this share of the frame is "huge" (a tree read
  /// as a person scored 0.63 at about 0.22 of the frame).
  static const bigPersonArea = 0.12;

  /// Confidence a huge person box needs.
  static const bigPersonThreshold = 0.65;

  /// Nobody on a real road fills this much of the frame; faces in vlogs did.
  static const maxPersonArea = 0.30;

  /// A cat box bigger than this is a misread (dark patch read as a cat).
  static const maxSmallAnimalArea = 0.10;

  /// Animal boxes wider than this (width / height) are misreads.
  static const maxAnimalAspect = 3.0;

  /// C9: rare classes that caused false alerts need more confidence.
  static const rareAnimalThreshold = 0.65;

  /// A same-type box this much inside a bigger one is the same object.
  static const containedFraction = 0.70;

  /// A person box overlapping a vehicle box this much is the vehicle.
  static const personOnVehicleIou = 0.50;

  /// ...when the vehicle is at most this much less sure than the person.
  static const personOnVehicleMargin = 0.10;

  /// A person box this much inside a two- or three-wheeler box is its rider.
  static const riderOverlap = 0.35;

  /// Two- / three-wheeler boxes this sure count for the rider check only
  /// (M6 still uses [vehicleThreshold]).
  static const riderBikeThreshold = 0.25;

  /// A crack / pothole / speed-bump box this much inside a vehicle box is on
  /// the vehicle.
  static const damageOnVehicleShare = 0.60;

  static double thresholdFor(HazardType type, {double? areaFrac}) {
    var t = confThreshold;
    if (type == HazardType.speedBump) t = speedBumpThreshold;
    if (type == HazardType.crack) t = crackThreshold;
    if (isAnimal(type)) t = animalThreshold;
    // Buffalo is common here and was missed, so only cat keeps the high gate.
    if (type == HazardType.cat) t = rareAnimalThreshold;
    if (type == HazardType.person) t = personThreshold;
    if (type == HazardType.person &&
        areaFrac != null &&
        areaFrac > bigPersonArea) {
      return bigPersonThreshold;
    }
    // Small distant boxes are weaker; do not relax animals (false positives).
    if (areaFrac != null &&
        areaFrac < 0.01 &&
        !isAnimal(type) &&
        type != HazardType.crack &&
        (type.isRoadHazard || type == HazardType.person)) {
      t = math.max(0.36, t - 0.08);
    }
    return t;
  }

  Interpreter? _interpreter;
  bool _ready = false;
  bool _nchw = false;
  int _inputSize = 640;
  List<int> _inShape = const [];
  List<int> _outShape = const [];

  /// Float32 in and out: hand TFLite the raw bytes. Nested lists cost one
  /// small allocation per value (1.2M per frame), which ran at ~0.1 fps.
  bool _rawFloatIo = false;

  double lastPeakScore = 0;
  String lastPeakLabel = '-';
  String lastDebug = 'not run';

  bool get isReady => _ready;
  int get inputSize => _inputSize;
  bool get isNchw => _nchw;
  List<int> get outShape => _outShape;

  IsolateInterpreter? _isolateRunner;

  /// Accelerator to try first (T2 / A1): `cpu` (default), `gpu` or `xnnpack`.
  /// Set at build time for phone tests, e.g.
  /// `flutter build apk --profile --dart-define=RAASTA_ACCEL=gpu`.
  /// A load error falls back to plain CPU, but a native crash cannot be
  /// caught: the explicit `xnnpack` delegate crashes (SIGSEGV in
  /// TfLiteXNNPackDelegateCreateWithThreadpool) with tflite_flutter 0.12.1 on
  /// the test phone, so it is opt-in only. Plain CPU already uses TFLite's
  /// built-in XNNPack for float models.
  static const accelRequest =
      String.fromEnvironment('RAASTA_ACCEL', defaultValue: 'cpu');

  /// CPU threads. `--dart-define=RAASTA_THREADS=6` to try more.
  static const threadCount =
      int.fromEnvironment('RAASTA_THREADS', defaultValue: 4);

  /// What the model actually runs on after [load].
  String accelerator = 'cpu';

  InterpreterOptions _options([String accel = 'cpu']) {
    // Keep creation on the platform thread. A delegate created here and then
    // invoked from another isolate can abort the process on some phones.
    final options = InterpreterOptions()..threads = threadCount;
    if (accel == 'xnnpack') {
      options.addDelegate(
        XNNPackDelegate(options: XNNPackDelegateOptions(numThreads: threadCount)),
      );
    } else if (accel == 'gpu') {
      options.addDelegate(
        GpuDelegateV2(
          options: GpuDelegateOptionsV2(isPrecisionLossAllowed: true),
        ),
      );
    }
    return options;
  }

  void _captureShapes() {
    final interpreter = _interpreter;
    if (interpreter == null) return;
    final inTensor = interpreter.getInputTensor(0);
    final outTensor = interpreter.getOutputTensor(0);
    _inShape = List<int>.from(inTensor.shape);
    _outShape = List<int>.from(outTensor.shape);
    _rawFloatIo = inTensor.type == TensorType.float32 &&
        outTensor.type == TensorType.float32;
    _nchw = _inShape.length == 4 && _inShape[1] == 3;
    if (_nchw) {
      _inputSize = _inShape[2];
    } else if (_inShape.length == 4) {
      _inputSize = _inShape[1];
    }
  }

  void _logLoaded() {
    final classCount = classCountFromOutShape(_outShape);
    final layout = _nchw ? 'NCHW' : 'NHWC';
    lastDebug =
        'loaded in=$_inShape out=$_outShape size=$_inputSize $layout '
        'C=${classCount ?? "?"} (expected $supportedClassCounts) '
        'accel=$accelerator threads=$threadCount';
    debugPrint('YoloM2 $lastDebug');
    if (classCount == null) {
      debugPrint(
        'YoloM2 warning: output $_outShape is not a known head '
        '(want $supportedClassCounts classes). Detection is off.',
      );
    }
  }

  /// True when this output shape carries the M6 vehicle classes.
  static bool hasVehicleClasses(List<int> outShape) =>
      _carriesVehicles(classCountFromOutShape(outShape));

  /// YOLO head width minus 4 box channels: 20 (Pass 7), 19 (Pass 6),
  /// 11 (Pass 5) or 8.
  static int? classCountFromOutShape(List<int> outShape) {
    final layout = _headLayout(outShape);
    return layout == null ? null : layout.channels - 4;
  }

  /// Which axis holds the 4 + C channels. Checks axis 1 first, as exported.
  static ({int channels, int anchors, bool channelsFirst})? _headLayout(
    List<int> outShape,
  ) {
    if (outShape.length < 3) return null;
    final d1 = outShape[1];
    final d2 = outShape[2];
    bool known(int c) => supportedClassCounts.contains(c - 4);
    if (known(d1)) return (channels: d1, anchors: d2, channelsFirst: true);
    if (known(d2)) return (channels: d2, anchors: d1, channelsFirst: false);
    return null;
  }

  Future<bool> load() async {
    if (_ready) return true;
    if (kIsWeb) return false;
    try {
      for (final accel in [accelRequest, if (accelRequest != 'cpu') 'cpu']) {
        try {
          final interpreter = await Interpreter.fromAsset(
            assetPath,
            options: _options(accel),
          );
          interpreter.allocateTensors();
          _interpreter = interpreter;
          accelerator = accel;
          break;
        } catch (e) {
          debugPrint('YoloM2 $accel unavailable, trying the next: $e');
        }
      }
      if (_interpreter == null) throw StateError('model failed to load');
      _captureShapes();
      // The GPU delegate is tied to the thread that created it, so it runs on
      // this isolate; CPU and XNNPack run in the background isolate.
      if (accelerator != 'gpu') {
        try {
          _isolateRunner = await IsolateInterpreter.create(
            address: _interpreter!.address,
            debugName: 'raasta-yolo',
          );
        } catch (e) {
          debugPrint('YoloM2 background runner unavailable: $e');
          _isolateRunner = null;
        }
      }
      _ready = true;
      _logLoaded();
      return true;
    } catch (e, st) {
      lastDebug = 'load failed: $e';
      debugPrint('YoloM2Interpreter load failed: $e\n$st');
      _ready = false;
      return false;
    }
  }

  /// Loads a model already read from assets. Safe inside a background isolate,
  /// where [Interpreter.fromAsset] cannot see the Flutter asset bundle.
  bool loadFromBytes(Uint8List bytes) {
    if (_ready) return true;
    try {
      _interpreter = Interpreter.fromBuffer(bytes, options: _options());
      _interpreter!.allocateTensors();
      _captureShapes();
      _ready = true;
      _logLoaded();
      return true;
    } catch (e, st) {
      lastDebug = 'load failed: $e';
      debugPrint('YoloM2Interpreter loadFromBytes failed: $e\n$st');
      _ready = false;
      return false;
    }
  }

  Float32List? runModel(Float32List flatIn) {
    final interpreter = _interpreter;
    if (interpreter == null || !_ready) return null;

    try {
      final prepared = _prepareRun(flatIn);
      interpreter.run(prepared.input, prepared.output);
      return _finishRun(prepared.output);
    } catch (e, st) {
      lastDebug = 'detect error: $e';
      debugPrint('YoloM2 detect failed: $e\n$st');
      return null;
    }
  }

  /// Runs the network off the UI isolate. The interpreter itself stays the one
  /// created on the platform thread.
  Future<Float32List?> runModelAsync(Float32List flatIn) async {
    final runner = _isolateRunner;
    if (runner == null || !_ready) return runModel(flatIn);
    final done = Completer<void>();
    _inFlight = done.future;
    try {
      final prepared = _prepareRun(flatIn);
      await runner.run(prepared.input, prepared.output);
      // Closed while the frame ran: the outputs may already be freed.
      if (!_ready) return null;
      return _finishRun(prepared.output);
    } catch (e, st) {
      lastDebug = 'detect error: $e';
      debugPrint('YoloM2 async detect failed: $e\n$st');
      return null;
    } finally {
      done.complete();
      if (identical(_inFlight, done.future)) _inFlight = null;
    }
  }

  /// The frame currently running in the background isolate, if any.
  Future<void>? _inFlight;

  ({Object input, Object output}) _prepareRun(Float32List flatIn) {
    final outElements = _outShape.fold<int>(1, (a, b) => a * b);
    if (_rawFloatIo) {
      return (
        input: flatIn.buffer.asUint8List(
          flatIn.offsetInBytes,
          flatIn.lengthInBytes,
        ),
        output: Uint8List(outElements * 4),
      );
    }
    final inputNested = flatIn.reshape<double>(_inShape);
    final flatOut = List<double>.filled(outElements, 0.0);
    final outputNested = flatOut.reshape<double>(_outShape);
    return (input: inputNested, output: outputNested);
  }

  Float32List _finishRun(Object outputNested) {
    final outElements = _outShape.fold<int>(1, (a, b) => a * b);
    final Float32List output;
    if (_rawFloatIo) {
      final view = _interpreter!.getOutputTensor(0).data;
      output = Uint8List.fromList(view).buffer.asFloat32List(0, outElements);
    } else {
      output = Float32List(outElements);
      _flattenDoubles(outputNested, output, 0);
    }
    var absSum = 0.0;
    for (final v in output) {
      absSum += v.abs();
    }
    lastDebug = 'outSum=${absSum.toStringAsFixed(2)} n=${output.length}';
    return output;
  }

  /// Frees the model. If a frame is still running in the background isolate
  /// (about 1 s on the test phone), the native interpreter is freed only after
  /// it finishes. Freeing it mid-run crashed the app (SIGSEGV in
  /// TfLiteInterpreterInvoke) when Drive closed.
  void close() {
    _ready = false;
    final runner = _isolateRunner;
    final interpreter = _interpreter;
    final pending = _inFlight;
    _isolateRunner = null;
    _interpreter = null;
    _inFlight = null;

    Future<void> release() async {
      if (pending != null) {
        try {
          await pending.timeout(const Duration(seconds: 5));
        } catch (_) {}
      }
      if (runner != null) await runner.close();
      interpreter?.close();
    }

    unawaited(release());
  }

  static YoloPreProcessResult preprocessStatic(img.Image rgb, int inputSize, bool isNchw) {
    final roi = _lowerRoi(rgb);
    // T5 night boost. This path (iPhone / BGRA) brightens R, G and B; the
    // Android YUV path brightens only the luma channel.
    final luma = _meanLuma(roi.image);
    final gamma = NightBoost.gammaFor(luma);
    final table = NightBoost.tableFor(gamma);
    if (table != null) {
      for (final p in roi.image) {
        p
          ..r = table[p.r.toInt().clamp(0, 255)]
          ..g = table[p.g.toInt().clamp(0, 255)]
          ..b = table[p.b.toInt().clamp(0, 255)];
      }
    }
    final letterboxed = _letterbox(roi.image, inputSize);
    final flatIn = _packInput(letterboxed.image, inputSize, isNchw);

    return YoloPreProcessResult(
      flatIn: flatIn,
      frameW: rgb.width,
      frameH: rgb.height,
      roiOffsetY: roi.offsetY,
      gain: letterboxed.gain,
      padX: letterboxed.padX,
      padY: letterboxed.padY,
      meanLuma: luma,
      gamma: gamma,
    );
  }

  /// Average brightness (0-255) of [image], sampled on a sparse grid.
  static double _meanLuma(img.Image image) {
    const step = NightBoost.sampleStep;
    var sum = 0.0;
    var n = 0;
    for (var y = step ~/ 2; y < image.height; y += step) {
      for (var x = step ~/ 2; x < image.width; x += step) {
        final p = image.getPixel(x, y);
        sum += 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
        n++;
      }
    }
    return n == 0 ? 255.0 : sum / n;
  }

  static YoloPostProcessResult postprocessStatic(YoloPostProcessData data) {
    final raw = _parseYoloOutput(
      data.output,
      outShape: data.outShape,
      inputSize: data.inputSize,
      gain: data.gain,
      padX: data.padX,
      padY: data.padY,
      roiOffsetY: data.roiOffsetY,
      frameW: data.frameW,
      frameH: data.frameH,
    );
    final vehicles = _vehicleNms(
      raw.vehicles,
      frameW: data.frameW.toDouble(),
      frameH: data.frameH.toDouble(),
    );
    // Riders: Pass 6 finds motorbikes weakly (two-wheeler mAP50 ~0.38), so in
    // the video test most riders had no bike box at 0.40 and were announced
    // as pedestrians. The rider check also uses bike boxes from 0.25.
    final bikes = _vehicleNms(
      raw.riderBikes,
      frameW: data.frameW.toDouble(),
      frameH: data.frameH.toDouble(),
    );
    final hits = dropRoadDamageOnVehicles(
      dropPersonsOnVehicles(
        _nms(
          raw.dets,
          frameW: data.frameW.toDouble(),
          frameH: data.frameH.toDouble(),
        ),
        [...vehicles, ...bikes],
      ),
      // Weak rickshaw / bike boxes count too: Karachi rickshaws often
      // score under 0.40.
      [...vehicles, ...bikes],
    );
    return YoloPostProcessResult(
      hits: hits,
      peakScore: raw.peakScore,
      peakLabel: raw.peakLabel,
      peakFate: raw.peakFate,
      vehicles: vehicles,
      hasVehicleClasses: hasVehicleClasses(data.outShape),
    );
  }

  /// Class 11-18 to facing. Odd ids are `_front`, even ids `_rear`.
  /// Null for hazard ids or a model without vehicle classes.
  static VehicleFacing? facingForClass(int id, int classCount) {
    if (!_carriesVehicles(classCount)) return null;
    if (id < numClasses || id >= vehicleModelClasses) return null;
    return (id - numClasses).isEven ? VehicleFacing.front : VehicleFacing.rear;
  }

  static Float32List _packInput(img.Image image, int size, bool isNchw) {
    final floats = Float32List(1 * 3 * size * size);
    if (isNchw) {
      var ri = 0;
      var gi = size * size;
      var bi = 2 * size * size;
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final p = image.getPixel(x, y);
          floats[ri++] = (p.r as num) / 255.0;
          floats[gi++] = (p.g as num) / 255.0;
          floats[bi++] = (p.b as num) / 255.0;
        }
      }
    } else {
      var i = 0;
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final p = image.getPixel(x, y);
          floats[i++] = (p.r as num) / 255.0;
          floats[i++] = (p.g as num) / 255.0;
          floats[i++] = (p.b as num) / 255.0;
        }
      }
    }
    return floats;
  }

  static int _flattenDoubles(dynamic node, Float32List out, int index) {
    if (node is num) {
      out[index] = node.toDouble();
      return index + 1;
    }
    if (node is List) {
      var i = index;
      for (final child in node) {
        i = _flattenDoubles(child, out, i);
      }
      return i;
    }
    return index;
  }

  static _Roi _lowerRoi(img.Image src) {
    if (lowerRoiFraction >= 0.999) {
      return _Roi(image: src, offsetY: 0);
    }
    final h = src.height;
    final y0 = (h * (1.0 - lowerRoiFraction)).floor().clamp(0, h - 1);
    final crop = img.copyCrop(
      src,
      x: 0,
      y: y0,
      width: src.width,
      height: h - y0,
    );
    return _Roi(image: crop, offsetY: y0);
  }

  static _Letterbox _letterbox(img.Image src, int size) {
    final scale = math.min(size / src.width, size / src.height);
    final nw = (src.width * scale).round().clamp(1, size);
    final nh = (src.height * scale).round().clamp(1, size);
    final resized = img.copyResize(
      src,
      width: nw,
      height: nh,
      interpolation: img.Interpolation.linear,
    );
    final canvas = img.Image(width: size, height: size);
    img.fill(canvas, color: img.ColorRgb8(114, 114, 114));
    final dx = ((size - nw) / 2).round();
    final dy = ((size - nh) / 2).round();
    img.compositeImage(canvas, resized, dstX: dx, dstY: dy);
    return _Letterbox(
      image: canvas,
      gain: scale,
      padX: dx.toDouble(),
      padY: dy.toDouble(),
    );
  }

  static _RawParseResult _parseYoloOutput(
    Float32List output, {
    required List<int> outShape,
    required int inputSize,
    required double gain,
    required double padX,
    required double padY,
    required int roiOffsetY,
    required int frameW,
    required int frameH,
  }) {
    final layout = _headLayout(outShape);
    if (layout == null) {
      return const _RawParseResult([], 0, '-');
    }
    final channels = layout.channels;
    final anchors = layout.anchors;
    final channelsFirst = layout.channelsFirst;
    final classCount = channels - 4;
    final withVehicles = _carriesVehicles(classCount);
    // Hazard ids come first in every export; vehicles follow on Pass 6 / 7,
    // and Pass 7 adds the general animal class after the vehicles.
    // The general animal class (Pass 7) is not read: it scored 0.004 mAP50
    // and fired "Animal close ahead" on a motorbike rider in the phone test.
    // Animals come from the named classes; an unsure split still says
    // "Animal".
    final hazardIds = [
      for (var c = 0; c < (withVehicles ? numClasses : classCount); c++) c,
      if (classCount >= animalModelClasses && readGenericAnimal)
        genericAnimalClass,
    ];

    double at(int c, int a) {
      final index = channelsFirst ? (c * anchors + a) : (a * channels + c);
      return output[index];
    }

    var peak = 0.0;
    var peakCls = -1;
    var peakFate = '-';
    final dets = <_Det>[];
    final vehicles = <_VehicleDet>[];
    final riderBikes = <_VehicleDet>[];

    for (var i = 0; i < anchors; i++) {
      if (withVehicles) {
        final v = _vehicleAt(
          i,
          at,
          classCount: classCount,
          inputSize: inputSize,
          gain: gain,
          padX: padX,
          padY: padY,
          roiOffsetY: roiOffsetY,
          frameW: frameW,
          frameH: frameH,
        );
        if (v != null) vehicles.add(v);
        final b = _vehicleAt(
          i,
          at,
          classCount: classCount,
          inputSize: inputSize,
          gain: gain,
          padX: padX,
          padY: padY,
          roiOffsetY: roiOffsetY,
          frameW: frameW,
          frameH: frameH,
          minScore: riderBikeThreshold,
          openOnly: true,
        );
        if (b != null) riderBikes.add(b);
        // Pass 8: a rider box hides the person boxes on it, like a bike.
        if (classCount == riderModelClasses) {
          final r = _vehicleAt(
            i,
            at,
            classCount: classCount,
            inputSize: inputSize,
            gain: gain,
            padX: padX,
            padY: padY,
            roiOffsetY: roiOffsetY,
            frameW: frameW,
            frameH: frameH,
            minScore: riderThreshold,
            onlyClass: riderClass,
          );
          if (r != null) riderBikes.add(r);
        }
      }

      // Debug peak and hazard alerts look at hazard classes only, so a
      // car on the road does not hide the pothole score.
      var bestCls = 0;
      var bestScore = -1.0;
      var animalSum = 0.0;
      for (final c in hazardIds) {
        final s = _probability(at(4 + c, i));
        if (s > bestScore) {
          bestScore = s;
          bestCls = c;
        }
        final t = _typeForClass(c, classCount);
        if (t != null && isAnimal(t)) animalSum += s;
      }
      // A2 / A3: the model splits its confidence between look-alike animals.
      final bestType = _typeForClass(bestCls, classCount);
      var unsureAnimal = false;
      if (bestType != null && isAnimal(bestType)) {
        final a = animalScore(bestScore, animalSum);
        bestScore = a.score;
        // The general class never says which animal.
        unsureAnimal = a.unsure || bestCls == genericAnimalClass;
      }
      // Pass 8: the same box scores higher as a rider than as a person.
      if (bestCls == 3 &&
          classCount == riderModelClasses &&
          _probability(at(4 + riderClass, i)) >= bestScore) {
        continue;
      }
      final isPeak = bestScore > peak;
      if (isPeak) {
        peak = bestScore;
        peakCls = bestCls;
        peakFate = 'low';
      }
      if (bestScore < 0.34) continue;

      var cx = at(0, i);
      var cy = at(1, i);
      var w = at(2, i);
      var h = at(3, i);

      if (cx <= 1.5 && cy <= 1.5 && w <= 1.5 && h <= 1.5) {
        cx *= inputSize;
        cy *= inputSize;
        w *= inputSize;
        h *= inputSize;
      }

      var x1 = (cx - w / 2 - padX) / gain;
      var y1 = (cy - h / 2 - padY) / gain;
      var x2 = (cx + w / 2 - padX) / gain;
      var y2 = (cy + h / 2 - padY) / gain;
      y1 += roiOffsetY;
      y2 += roiOffsetY;

      x1 = x1.clamp(0.0, frameW - 1.0);
      x2 = x2.clamp(0.0, frameW - 1.0);
      y1 = y1.clamp(0.0, frameH - 1.0);
      y2 = y2.clamp(0.0, frameH - 1.0);
      if (x2 - x1 < 2 || y2 - y1 < 2) {
        if (isPeak) peakFate = 'degenerate box';
        continue;
      }

      final type = _typeForClass(bestCls, classCount);
      if (type == null) {
        if (isPeak) peakFate = 'unknown class';
        continue;
      }
      final areaFrac =
          ((x2 - x1) * (y2 - y1)) / math.max(1.0, frameW * frameH);
      final need = thresholdFor(type, areaFrac: areaFrac);
      if (bestScore < need) {
        if (isPeak) peakFate = 'below ${need.toStringAsFixed(2)}';
        continue;
      }

      final reject = _falsePositiveReason(
        type: type,
        x1: x1,
        y1: y1,
        x2: x2,
        y2: y2,
        frameW: frameW,
        frameH: frameH,
      );
      if (reject != null) {
        if (isPeak) peakFate = reject;
        continue;
      }

      if (isPeak) peakFate = 'kept';
      dets.add(
        _Det(
          type: type,
          confidence: bestScore,
          x1: x1,
          y1: y1,
          x2: x2,
          y2: y2,
          unsureAnimal: unsureAnimal,
        ),
      );
    }

    final peakType = peakCls >= 0 ? _typeForClass(peakCls, classCount) : null;
    return _RawParseResult(
      dets,
      peak,
      peakType?.name ?? '-',
      peakFate,
      vehicles,
      riderBikes,
    );
  }

  /// Best vehicle class at one anchor, as a frame-pixel box, or null.
  static _VehicleDet? _vehicleAt(
    int anchor,
    double Function(int c, int a) at, {
    required int classCount,
    required int inputSize,
    required double gain,
    required double padX,
    required double padY,
    required int roiOffsetY,
    required int frameW,
    required int frameH,
    double minScore = vehicleThreshold,
    bool openOnly = false,
    int? onlyClass,
  }) {
    var bestCls = -1;
    var bestScore = minScore;
    // Ids 11-14 are two- and three-wheelers ("open": the rider is visible).
    final first = onlyClass ?? numClasses;
    final last = onlyClass != null
        ? onlyClass + 1
        : (openOnly ? numClasses + 4 : vehicleModelClasses);
    for (var c = first; c < last; c++) {
      final s = _probability(at(4 + c, anchor));
      if (s >= bestScore) {
        bestScore = s;
        bestCls = c;
      }
    }
    if (bestCls < 0) return null;
    // A rider box (Pass 8) has no facing; it is never sent to M6.
    final facing = onlyClass != null
        ? VehicleFacing.front
        : facingForClass(bestCls, classCount);
    if (facing == null) return null;

    var cx = at(0, anchor);
    var cy = at(1, anchor);
    var w = at(2, anchor);
    var h = at(3, anchor);
    if (cx <= 1.5 && cy <= 1.5 && w <= 1.5 && h <= 1.5) {
      cx *= inputSize;
      cy *= inputSize;
      w *= inputSize;
      h *= inputSize;
    }
    final x1 = ((cx - w / 2 - padX) / gain).clamp(0.0, frameW - 1.0);
    final x2 = ((cx + w / 2 - padX) / gain).clamp(0.0, frameW - 1.0);
    final y1 = ((cy - h / 2 - padY) / gain + roiOffsetY)
        .clamp(0.0, frameH - 1.0);
    final y2 = ((cy + h / 2 - padY) / gain + roiOffsetY)
        .clamp(0.0, frameH - 1.0);
    if (x2 - x1 < 2 || y2 - y1 < 2) return null;
    return _VehicleDet(
      // Ids 11-14: two- and three-wheelers, front and rear.
      open: onlyClass != null || bestCls < numClasses + 4,
      facing: facing,
      confidence: bestScore,
      x1: x1,
      y1: y1,
      x2: x2,
      y2: y2,
    );
  }

  /// One box per vehicle, across front and rear: YOLO can fire both on the
  /// same car seen at an angle. Output is normalised 0-1.
  static List<VehicleObservation> _vehicleNms(
    List<_VehicleDet> dets, {
    required double frameW,
    required double frameH,
  }) {
    if (dets.isEmpty || frameW <= 0 || frameH <= 0) return const [];
    final ranked = List<_VehicleDet>.of(dets)
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    final kept = <_VehicleDet>[];
    for (final d in ranked) {
      var overlaps = false;
      for (final k in kept) {
        if (_boxIou(d.x1, d.y1, d.x2, d.y2, k.x1, k.y1, k.x2, k.y2) >
            vehicleIouThreshold) {
          overlaps = true;
          break;
        }
      }
      if (!overlaps) kept.add(d);
    }
    return [
      for (final d in kept)
        VehicleObservation(
          open: d.open,
          facing: d.facing,
          confidence: d.confidence,
          left: (d.x1 / frameW).clamp(0.0, 1.0),
          top: (d.y1 / frameH).clamp(0.0, 1.0),
          right: (d.x2 / frameW).clamp(0.0, 1.0),
          bottom: (d.y2 / frameH).clamp(0.0, 1.0),
        ),
    ];
  }

  static double _boxIou(
    double ax1,
    double ay1,
    double ax2,
    double ay2,
    double bx1,
    double by1,
    double bx2,
    double by2,
  ) {
    final iw = math.max(0.0, math.min(ax2, bx2) - math.max(ax1, bx1));
    final ih = math.max(0.0, math.min(ay2, by2) - math.max(ay1, by1));
    final inter = iw * ih;
    final union =
        (ax2 - ax1) * (ay2 - ay1) + (bx2 - bx1) * (by2 - by1) - inter;
    return union <= 0 ? 0 : inter / union;
  }

  /// Why a box looks like sky, dashboard/hood, or a huge fill, or null to
  /// keep it. [minBoxAreaFraction] is low so far-ahead hazards still pass.
  static String? _falsePositiveReason({
    required HazardType type,
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    required int frameW,
    required int frameH,
  }) {
    if (frameW <= 0 || frameH <= 0) return 'no frame';
    final boxW = x2 - x1;
    final boxH = y2 - y1;
    if (boxW < 2 || boxH < 2) return 'degenerate box';
    final areaFrac = (boxW * boxH) / (frameW * frameH);
    final area = areaFrac.toStringAsFixed(2);
    // A pothole right in front of the car legitimately fills the frame.
    final maxArea = type == HazardType.pothole ? 0.65 : maxBoxAreaFraction;
    if (areaFrac > maxArea) return 'too big $area';
    final minArea =
        type == HazardType.crack ? 0.00032 : minBoxAreaFraction;
    if (areaFrac < minArea) return 'too small';

    final centerY = ((y1 + y2) / 2) / frameH;
    final yBot = y2 / frameH;
    final widthFrac = boxW / frameW;
    final aspect = boxW / boxH;

    // Wide strip sitting on the dashboard / bonnet.
    if (yBot > 0.94 && widthFrac > 0.50) return 'dashboard strip';
    if (centerY > 0.93 && areaFrac > 0.10) return 'dashboard fill';

    if (type.isRoadHazard) {
      // Only drop boxes sitting wholly in the sky. Far hazards sit in the
      // upper third of a tilted mount and must still alert.
      if (yBot < 0.18) return 'sky band';
      final ratio = aspect.toStringAsFixed(1);
      if (type == HazardType.pothole && aspect > 4.5) return 'too wide $ratio';
      // Painted breakers are wide. A flat cap of 12 killed the 0.63
      // speedump1 box. Allow a long bar on the road surface; still kill
      // a horizon line in the upper frame.
      if (type == HazardType.speedBump) {
        final cap = yBot >= 0.40 ? 22.0 : 12.0;
        if (aspect > cap) return 'too wide $ratio';
      }
      if (type != HazardType.crack &&
          type != HazardType.speedBump &&
          aspect > 6.5) {
        return 'too wide $ratio';
      }
    } else if (type.isLifeHazard) {
      if (centerY < 0.08) return 'sky band';
      if (type == HazardType.person && areaFrac > maxPersonArea) {
        return 'person too big $area';
      }
      // Cats only: a close goat read as "dog" filled 0.19 of the frame and
      // was wrongly dropped (video test), so big dog boxes still alert.
      if (type == HazardType.cat && areaFrac > maxSmallAnimalArea) {
        return 'too big for a ${type.name} $area';
      }
      if (isAnimal(type) && aspect > maxAnimalAspect) {
        return 'too wide ${aspect.toStringAsFixed(1)}';
      }
    }

    return null;
  }

  /// Test access to the box filter.
  @visibleForTesting
  static String? falsePositiveReason({
    required HazardType type,
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    required int frameW,
    required int frameH,
  }) =>
      _falsePositiveReason(
        type: type,
        x1: x1,
        y1: y1,
        x2: x2,
        y2: y2,
        frameW: frameW,
        frameH: frameH,
      );

  /// Drops "person" boxes that sit on a vehicle box: the model read the car
  /// as a person (car rear at 0.53 in the phone video). Needs the Pass 6
  /// vehicle classes; with no vehicles the list is returned unchanged.
  ///
  /// Riders: a person box that overlaps a two- or three-wheeler box by
  /// [riderOverlap] of its own area is the rider or driver, not a pedestrian
  /// (motorbike riders gave pedestrian alerts in the video test).
  static List<HazardDetection> dropPersonsOnVehicles(
    List<HazardDetection> hits,
    List<VehicleObservation> vehicles,
  ) {
    if (vehicles.isEmpty) return hits;
    bool onVehicle(HazardDetection h) => vehicles.any((v) {
          if (v.open && _overlapShare(h, v) >= riderOverlap) return true;
          return v.confidence >= h.confidence - personOnVehicleMargin &&
              _boxIou(h.left!, h.top!, h.right!, h.bottom!, v.left, v.top,
                      v.right, v.bottom) >
                  personOnVehicleIou;
        });
    return [
      for (final h in hits)
        if (h.type != HazardType.person || h.left == null || !onVehicle(h)) h,
    ];
  }

  /// Drops crack / pothole / speed-bump boxes that lie on a vehicle: a
  /// rickshaw's side panel read as "Crack 47%", and a rickshaw's rear as
  /// "Speed bump 54%" (test4 video). These sit on the road surface, never
  /// on a vehicle. A pothole or bump in front of or under a vehicle only
  /// overlaps its lower edge, so it is kept.
  static List<HazardDetection> dropRoadDamageOnVehicles(
    List<HazardDetection> hits,
    List<VehicleObservation> vehicles,
  ) {
    if (vehicles.isEmpty) return hits;
    return [
      for (final h in hits)
        if ((h.type != HazardType.crack &&
                h.type != HazardType.pothole &&
                h.type != HazardType.speedBump) ||
            h.left == null ||
            !vehicles.any((v) => _overlapShare(h, v) >= damageOnVehicleShare))
          h,
    ];
  }

  /// Share of the person box [h] that lies inside vehicle box [v].
  static double _overlapShare(HazardDetection h, VehicleObservation v) {
    final iw = math.min(h.right!, v.right) - math.max(h.left!, v.left);
    final ih = math.min(h.bottom!, v.bottom) - math.max(h.top!, v.top);
    if (iw <= 0 || ih <= 0) return 0;
    final area = (h.right! - h.left!) * (h.bottom! - h.top!);
    return area <= 0 ? 0 : iw * ih / area;
  }

  /// Class scores are probabilities in [0, 1]. Some exports emit logits.
  static double _probability(double raw) {
    if (raw.isNaN) return 0;
    if (raw >= 0 && raw <= 1) return raw;
    final x = raw.clamp(-12.0, 12.0);
    return 1 / (1 + math.exp(-x));
  }

  /// Hazard type for ids 0-10 (Pass 5 and Pass 6), or the older 8-class
  /// export. Vehicle ids 11-18 and unknown ids are null, so they are never
  /// reported as potholes.
  @visibleForTesting
  static HazardType? typeForClass(int id, int classCount) =>
      _typeForClass(id, classCount);

  static HazardType? _typeForClass(int id, int classCount) {
    if (classCount == numClasses || _carriesVehicles(classCount)) {
      return switch (id) {
        0 => HazardType.pothole,
        1 => HazardType.crack,
        2 => HazardType.speedBump,
        3 => HazardType.person,
        4 => HazardType.cow,
        5 => HazardType.buffalo,
        6 => HazardType.dog,
        7 => HazardType.cat,
        8 => HazardType.horse,
        9 => HazardType.donkey,
        10 => HazardType.goat,
        // Pass 7 general animal: counted as an animal on the road and worded
        // "Animal" (unsureAnimal), never as a guessed species.
        genericAnimalClass when classCount >= animalModelClasses =>
          HazardType.cow,
        _ => null,
      };
    }
    if (classCount == 8) {
      return switch (id) {
        0 => HazardType.pothole,
        1 => HazardType.crack,
        2 => HazardType.speedBump,
        3 => HazardType.person,
        4 => HazardType.cow,
        5 => HazardType.dog,
        6 => HazardType.goat,
        7 => HazardType.horse,
        _ => null,
      };
    }
    return null;
  }

  static List<HazardDetection> _nms(
    List<_Det> dets, {
    required double frameW,
    required double frameH,
  }) {
    if (dets.isEmpty) return const [];
    final ranked = List<_Det>.of(dets)
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    final kept = <_Det>[];
    final suppressed = List<bool>.filled(ranked.length, false);
    for (var i = 0; i < ranked.length; i++) {
      if (suppressed[i]) continue;
      kept.add(ranked[i]);
      for (var j = i + 1; j < ranked.length; j++) {
        if (suppressed[j]) continue;
        // Same class only: a person on a bump must not wipe the bump.
        if (ranked[i].type != ranked[j].type) continue;
        if (_iou(ranked[i], ranked[j]) > iouThreshold ||
            _containment(ranked[i], ranked[j]) > containedFraction) {
          suppressed[j] = true;
        }
      }
    }
    return [
      for (final d in kept)
        HazardDetection(
          type: d.type,
          confidence: d.confidence,
          unsureAnimal: d.unsureAnimal,
          range: _rangeFromBox(d, frameW, frameH),
          left: (d.x1 / frameW).clamp(0.0, 1.0),
          top: (d.y1 / frameH).clamp(0.0, 1.0),
          right: (d.x2 / frameW).clamp(0.0, 1.0),
          bottom: (d.y2 / frameH).clamp(0.0, 1.0),
        ),
    ];
  }

  static HazardRange _rangeFromBox(_Det d, double frameW, double frameH) {
    final boxW = math.max(1.0, d.x2 - d.x1);
    final boxH = math.max(1.0, d.y2 - d.y1);
    final areaFrac = (boxW * boxH) / math.max(1.0, frameW * frameH);
    final yNorm = frameH <= 0 ? 0.5 : ((d.y1 + d.y2) / 2) / frameH;
    // Prefer far/mid so voice fires with time to react, not only when close.
    if (d.type.isRoadHazard) {
      if (areaFrac > 0.07 || yNorm > 0.80) return HazardRange.near;
      if (areaFrac < 0.018 || yNorm < 0.58) return HazardRange.far;
      return HazardRange.mid;
    }
    if (areaFrac > 0.09 || yNorm > 0.78) return HazardRange.near;
    if (areaFrac < 0.020 || yNorm < 0.42) return HazardRange.far;
    return HazardRange.mid;
  }

  /// Share of the smaller box that lies inside the other one. A box inside a
  /// box ("CLOSE CLOSE") has a low IoU but a high containment.
  static double _containment(_Det a, _Det b) {
    final x1 = math.max(a.x1, b.x1);
    final y1 = math.max(a.y1, b.y1);
    final x2 = math.min(a.x2, b.x2);
    final y2 = math.min(a.y2, b.y2);
    final inter = math.max(0, x2 - x1) * math.max(0, y2 - y1);
    final smaller = math.min(a.area, b.area);
    return smaller <= 0 ? 0 : inter / smaller;
  }

  /// Test access to NMS on plain boxes (pixels in a [frameW] x [frameH] frame).
  @visibleForTesting
  static List<HazardDetection> debugNms(
    List<({HazardType type, double conf, double x1, double y1, double x2, double y2})>
        boxes, {
    required double frameW,
    required double frameH,
  }) =>
      _nms(
        [
          for (final b in boxes)
            _Det(
              type: b.type,
              confidence: b.conf,
              x1: b.x1,
              y1: b.y1,
              x2: b.x2,
              y2: b.y2,
            ),
        ],
        frameW: frameW,
        frameH: frameH,
      );

  static double _iou(_Det a, _Det b) {
    final x1 = math.max(a.x1, b.x1);
    final y1 = math.max(a.y1, b.y1);
    final x2 = math.min(a.x2, b.x2);
    final y2 = math.min(a.y2, b.y2);
    final inter = math.max(0, x2 - x1) * math.max(0, y2 - y1);
    final union = a.area + b.area - inter;
    return union <= 0 ? 0 : inter / union;
  }
}

class _Roi {
  const _Roi({required this.image, required this.offsetY});
  final img.Image image;
  final int offsetY;
}

class _Letterbox {
  const _Letterbox({
    required this.image,
    required this.gain,
    required this.padX,
    required this.padY,
  });
  final img.Image image;
  final double gain;
  final double padX;
  final double padY;
}

class _Det {
  const _Det({
    required this.type,
    required this.confidence,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    this.unsureAnimal = false,
  });
  final bool unsureAnimal;
  final HazardType type;
  final double confidence;
  final double x1, y1, x2, y2;
  double get area => math.max(0, x2 - x1) * math.max(0, y2 - y1);
}

class _VehicleDet {
  const _VehicleDet({
    required this.facing,
    required this.confidence,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    this.open = false,
  });
  final bool open;
  final VehicleFacing facing;
  final double confidence;
  final double x1, y1, x2, y2;
}
