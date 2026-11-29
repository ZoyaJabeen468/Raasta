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
  });
  final Float32List flatIn;
  final int frameW;
  final int frameH;
  final int roiOffsetY;
  final double gain;
  final double padX;
  final double padY;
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
  ]);
  final List<_Det> dets;
  final List<_VehicleDet> vehicles;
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

  /// Head widths we can read: Pass 6, Pass 5, legacy 8-class.
  static const supportedClassCounts = {vehicleModelClasses, numClasses, 8};

  /// Vehicle boxes below this are not sent to M6. The flow estimator has its
  /// own, stricter gate.
  static const vehicleThreshold = 0.40;

  /// Same vehicle seen as both front and rear: keep the stronger box.
  static const vehicleIouThreshold = 0.50;

  static const confThreshold = 0.42;
  /// Same as pothole. 0.50 was dropping real painted breakers (0.43–0.49).
  static const speedBumpThreshold = 0.42;
  /// Pass 5 crack mAP50 is 0.18. A slightly lower gate surfaces more of
  /// the weak class; sky / dashboard filters still cut lane-line FPs.
  static const crackThreshold = 0.34;
  static const personThreshold = 0.40;
  static const animalThreshold = 0.58;
  static const iouThreshold = 0.45;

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

  static double thresholdFor(HazardType type, {double? areaFrac}) {
    var t = confThreshold;
    if (type == HazardType.speedBump) t = speedBumpThreshold;
    if (type == HazardType.crack) t = crackThreshold;
    if (isAnimal(type)) t = animalThreshold;
    if (type == HazardType.person) t = personThreshold;
    // Small distant boxes are weaker; do not relax animals (false positives).
    if (areaFrac != null &&
        areaFrac < 0.01 &&
        !isAnimal(type) &&
        (type.isRoadHazard || type == HazardType.person)) {
      final floor = type == HazardType.crack ? 0.30 : 0.36;
      t = math.max(floor, t - 0.08);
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

  /// Accelerator to try first (T2 / A1): `xnnpack` (default), `gpu` or `cpu`.
  /// Set at build time for phone tests, e.g.
  /// `flutter build apk --profile --dart-define=RAASTA_ACCEL=gpu`.
  /// If it fails to load, the model falls back to plain CPU.
  static const accelRequest =
      String.fromEnvironment('RAASTA_ACCEL', defaultValue: 'xnnpack');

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
      classCountFromOutShape(outShape) == vehicleModelClasses;

  /// YOLO head width minus 4 box channels: 19 (Pass 6), 11 (Pass 5) or 8.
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
      for (final accel in {accelRequest, 'cpu'}) {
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
    try {
      final prepared = _prepareRun(flatIn);
      await runner.run(prepared.input, prepared.output);
      return _finishRun(prepared.output);
    } catch (e, st) {
      lastDebug = 'detect error: $e';
      debugPrint('YoloM2 async detect failed: $e\n$st');
      return null;
    }
  }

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

  void close() {
    final runner = _isolateRunner;
    _isolateRunner = null;
    if (runner != null) {
      unawaited(runner.close());
    }
    _interpreter?.close();
    _interpreter = null;
    _ready = false;
  }

  static YoloPreProcessResult preprocessStatic(img.Image rgb, int inputSize, bool isNchw) {
    final roi = _lowerRoi(rgb);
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
    );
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
    final hits = _nms(
      raw.dets,
      frameW: data.frameW.toDouble(),
      frameH: data.frameH.toDouble(),
    );
    return YoloPostProcessResult(
      hits: hits,
      peakScore: raw.peakScore,
      peakLabel: raw.peakLabel,
      peakFate: raw.peakFate,
      vehicles: _vehicleNms(
        raw.vehicles,
        frameW: data.frameW.toDouble(),
        frameH: data.frameH.toDouble(),
      ),
      hasVehicleClasses: hasVehicleClasses(data.outShape),
    );
  }

  /// Class 11-18 to facing. Odd ids are `_front`, even ids `_rear`.
  /// Null for hazard ids or a model without vehicle classes.
  static VehicleFacing? facingForClass(int id, int classCount) {
    if (classCount != vehicleModelClasses) return null;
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
    final withVehicles = classCount == vehicleModelClasses;
    // Hazard ids come first in every export; vehicles follow on Pass 6.
    final hazardCount = withVehicles ? numClasses : classCount;

    double at(int c, int a) {
      final index = channelsFirst ? (c * anchors + a) : (a * channels + c);
      return output[index];
    }

    var peak = 0.0;
    var peakCls = -1;
    var peakFate = '-';
    final dets = <_Det>[];
    final vehicles = <_VehicleDet>[];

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
      }

      // Debug peak and hazard alerts look at hazard classes only, so a
      // car on the road does not hide the pothole score.
      var bestCls = 0;
      var bestScore = -1.0;
      for (var c = 0; c < hazardCount; c++) {
        final s = _probability(at(4 + c, i));
        if (s > bestScore) {
          bestScore = s;
          bestCls = c;
        }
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
  }) {
    var bestCls = -1;
    var bestScore = vehicleThreshold;
    for (var c = numClasses; c < classCount; c++) {
      final s = _probability(at(4 + c, anchor));
      if (s >= bestScore) {
        bestScore = s;
        bestCls = c;
      }
    }
    if (bestCls < 0) return null;
    final facing = facingForClass(bestCls, classCount);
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
    }

    return null;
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
    if (classCount == numClasses || classCount == vehicleModelClasses) {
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
        if (_iou(ranked[i], ranked[j]) > iouThreshold) suppressed[j] = true;
      }
    }
    return [
      for (final d in kept)
        HazardDetection(
          type: d.type,
          confidence: d.confidence,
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
  });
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
  });
  final VehicleFacing facing;
  final double confidence;
  final double x1, y1, x2, y2;
}
