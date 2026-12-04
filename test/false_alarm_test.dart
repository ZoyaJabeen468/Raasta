import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/hazard_phrases.dart';
import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/models/vehicle_observation.dart';
import 'package:raasta/data/services/camera_yolo_detector.dart';
import 'package:raasta/data/services/hazard_detector.dart';
import 'package:raasta/data/services/yolo_m2_interpreter.dart';

/// Fixes from the phone video test on 2026-12-01.
void main() {
  const fw = 1000, fh = 1000;

  /// Box filter result for a box given as 0-1 corners.
  String? reject(HazardType type, double l, double t, double r, double b) =>
      YoloM2Interpreter.falsePositiveReason(
        type: type,
        x1: l * fw,
        y1: t * fh,
        x2: r * fw,
        y2: b * fh,
        frameW: fw,
        frameH: fh,
      );

  group('Person boxes', () {
    test('a huge person box needs 0.65 (tree read as a person at 0.63)', () {
      expect(YoloM2Interpreter.thresholdFor(HazardType.person, areaFrac: 0.22),
          0.65);
      expect(YoloM2Interpreter.thresholdFor(HazardType.person, areaFrac: 0.05),
          YoloM2Interpreter.personThreshold);
    });

    test('a person filling over 30% of the frame is rejected (faces)', () {
      expect(reject(HazardType.person, 0.1, 0.3, 0.8, 0.9), contains('too big'));
      expect(reject(HazardType.person, 0.4, 0.5, 0.6, 0.9), isNull);
    });

    test('a person box on a car box is dropped (car rear read as a person)',
        () {
      const person = HazardDetection(
        type: HazardType.person,
        confidence: 0.53,
        left: 0.30,
        top: 0.40,
        right: 0.70,
        bottom: 0.85,
      );
      const pothole = HazardDetection(
        type: HazardType.pothole,
        confidence: 0.60,
        left: 0.30,
        top: 0.40,
        right: 0.70,
        bottom: 0.85,
      );
      const car = VehicleObservation(
        facing: VehicleFacing.rear,
        confidence: 0.50,
        left: 0.32,
        top: 0.42,
        right: 0.70,
        bottom: 0.86,
      );
      final kept =
          YoloM2Interpreter.dropPersonsOnVehicles([person, pothole], [car]);
      expect(kept.map((h) => h.type), [HazardType.pothole]);
    });

    test('a real person next to a car is kept', () {
      const person = HazardDetection(
        type: HazardType.person,
        confidence: 0.70,
        left: 0.05,
        top: 0.40,
        right: 0.20,
        bottom: 0.85,
      );
      const car = VehicleObservation(
        facing: VehicleFacing.rear,
        confidence: 0.80,
        left: 0.30,
        top: 0.42,
        right: 0.70,
        bottom: 0.86,
      );
      expect(YoloM2Interpreter.dropPersonsOnVehicles([person], [car]),
          hasLength(1));
    });

    test('a much surer person on a weak car box is kept', () {
      const person = HazardDetection(
        type: HazardType.person,
        confidence: 0.80,
        left: 0.30,
        top: 0.40,
        right: 0.70,
        bottom: 0.85,
      );
      const car = VehicleObservation(
        facing: VehicleFacing.front,
        confidence: 0.45,
        left: 0.30,
        top: 0.40,
        right: 0.70,
        bottom: 0.85,
      );
      expect(YoloM2Interpreter.dropPersonsOnVehicles([person], [car]),
          hasLength(1));
    });
  });

  group('Riders (video test 2)', () {
    const rider = HazardDetection(
      type: HazardType.person,
      confidence: 0.57,
      left: 0.40,
      top: 0.40,
      right: 0.50,
      bottom: 0.70,
    );

    test('a person on a motorbike is the rider, not a pedestrian', () {
      const bike = VehicleObservation(
        open: true,
        facing: VehicleFacing.rear,
        confidence: 0.45,
        left: 0.39,
        top: 0.52,
        right: 0.51,
        bottom: 0.75,
      );
      expect(YoloM2Interpreter.dropPersonsOnVehicles([rider], [bike]),
          isEmpty);
    });

    test('a pedestrian beside a motorbike is kept', () {
      const bike = VehicleObservation(
        open: true,
        facing: VehicleFacing.rear,
        confidence: 0.45,
        left: 0.55,
        top: 0.52,
        right: 0.70,
        bottom: 0.75,
      );
      expect(YoloM2Interpreter.dropPersonsOnVehicles([rider], [bike]),
          hasLength(1));
    });

    test('the same overlap with a car does not hide the person', () {
      const car = VehicleObservation(
        facing: VehicleFacing.rear,
        confidence: 0.45,
        left: 0.39,
        top: 0.52,
        right: 0.51,
        bottom: 0.75,
      );
      expect(YoloM2Interpreter.dropPersonsOnVehicles([rider], [car]),
          hasLength(1));
    });
  });

  group('Cracks (video test 3)', () {
    test('cracks need 0.45, with no discount for small boxes', () {
      expect(YoloM2Interpreter.thresholdFor(HazardType.crack), 0.45);
      expect(
          YoloM2Interpreter.thresholdFor(HazardType.crack, areaFrac: 0.005),
          0.45);
    });

    test('small potholes still get the far-away discount', () {
      expect(
        YoloM2Interpreter.thresholdFor(HazardType.pothole, areaFrac: 0.005),
        lessThan(YoloM2Interpreter.confThreshold),
      );
    });

    const rickshaw = VehicleObservation(
      open: true,
      facing: VehicleFacing.rear,
      confidence: 0.50,
      left: 0.00,
      top: 0.30,
      right: 0.20,
      bottom: 0.70,
    );

    test('a crack on the side of a rickshaw is dropped', () {
      const crack = HazardDetection(
        type: HazardType.crack,
        confidence: 0.47,
        left: 0.01,
        top: 0.35,
        right: 0.15,
        bottom: 0.65,
      );
      expect(
          YoloM2Interpreter.dropRoadDamageOnVehicles([crack], [rickshaw]),
          isEmpty);
    });

    test('a pothole just in front of a car is kept', () {
      const car = VehicleObservation(
        facing: VehicleFacing.rear,
        confidence: 0.80,
        left: 0.35,
        top: 0.40,
        right: 0.65,
        bottom: 0.60,
      );
      const pothole = HazardDetection(
        type: HazardType.pothole,
        confidence: 0.60,
        left: 0.40,
        top: 0.57,
        right: 0.60,
        bottom: 0.70,
      );
      expect(YoloM2Interpreter.dropRoadDamageOnVehicles([pothole], [car]),
          hasLength(1));
    });

    test('a speed bump on the back of a rickshaw is dropped', () {
      // test4 video: "Speed bump 54%" on a rickshaw rear.
      const bump = HazardDetection(
        type: HazardType.speedBump,
        confidence: 0.54,
        left: 0.02,
        top: 0.50,
        right: 0.18,
        bottom: 0.66,
      );
      expect(YoloM2Interpreter.dropRoadDamageOnVehicles([bump], [rickshaw]),
          isEmpty);
    });

    test('a speed bump across the road behind a car is kept', () {
      const car = VehicleObservation(
        facing: VehicleFacing.rear,
        confidence: 0.80,
        left: 0.35,
        top: 0.40,
        right: 0.65,
        bottom: 0.60,
      );
      // Wide bar on the road; only its middle touches the car's bumper.
      const bump = HazardDetection(
        type: HazardType.speedBump,
        confidence: 0.60,
        left: 0.05,
        top: 0.58,
        right: 0.95,
        bottom: 0.66,
      );
      expect(YoloM2Interpreter.dropRoadDamageOnVehicles([bump], [car]),
          hasLength(1));
    });

    test('a person is not touched by the road-damage rule', () {
      const person = HazardDetection(
        type: HazardType.person,
        confidence: 0.60,
        left: 0.01,
        top: 0.35,
        right: 0.15,
        bottom: 0.65,
      );
      expect(
          YoloM2Interpreter.dropRoadDamageOnVehicles([person], [rickshaw]),
          hasLength(1));
    });
  });

  group('Animal boxes', () {
    test('a cat filling over 10% of the frame is rejected', () {
      expect(reject(HazardType.cat, 0.1, 0.5, 0.9, 0.75), isNotNull);
      expect(reject(HazardType.cat, 0.45, 0.7, 0.55, 0.8), isNull);
    });

    test('a big close "dog" (a goat crossing) still alerts', () {
      // 0.19 of the frame, like the near goat-hit in the video test.
      expect(reject(HazardType.dog, 0.3, 0.45, 0.7, 0.925), isNull);
    });

    test('a very wide animal box is rejected', () {
      expect(reject(HazardType.cow, 0.1, 0.6, 0.6, 0.7), contains('too wide'));
      expect(reject(HazardType.cow, 0.3, 0.5, 0.5, 0.7), isNull);
    });

    test('C9: cat needs 0.65; buffalo is common, so it uses the normal gate',
        () {
      expect(YoloM2Interpreter.thresholdFor(HazardType.cat), 0.65);
      expect(YoloM2Interpreter.thresholdFor(HazardType.buffalo),
          YoloM2Interpreter.animalThreshold);
      expect(YoloM2Interpreter.thresholdFor(HazardType.cow),
          YoloM2Interpreter.animalThreshold);
    });
  });

  group('Box clean-up', () {
    test('a box inside a box of the same type is merged (CLOSE CLOSE)', () {
      final kept = YoloM2Interpreter.debugNms(
        [
          (type: HazardType.person, conf: 0.46, x1: 300, y1: 300, x2: 700, y2: 900),
          (type: HazardType.person, conf: 0.44, x1: 420, y1: 320, x2: 600, y2: 700),
        ],
        frameW: 1000,
        frameH: 1000,
      );
      expect(kept, hasLength(1));
      expect(kept.single.confidence, 0.46);
    });

    test('two separate potholes stay two', () {
      final kept = YoloM2Interpreter.debugNms(
        [
          (type: HazardType.pothole, conf: 0.6, x1: 100, y1: 700, x2: 300, y2: 800),
          (type: HazardType.pothole, conf: 0.5, x1: 600, y1: 700, x2: 800, y2: 800),
        ],
        frameW: 1000,
        frameH: 1000,
      );
      expect(kept, hasLength(2));
    });
  });

  group('Two-frame confirmation for huge person boxes', () {
    late CameraYoloHazardDetector detector;
    late List<HazardDetection> out;
    final t0 = DateTime(2026, 12, 1, 15);

    setUp(() {
      detector = CameraYoloHazardDetector()..speedKph = 40;
      out = [];
      detector.detections.listen(out.add);
    });
    tearDown(() => detector.dispose());

    Future<void> frame(int i, double conf) async {
      detector.debugProcessHits([
        HazardDetection(
          type: HazardType.person,
          confidence: conf,
          left: 0.25,
          top: 0.35,
          right: 0.75,
          bottom: 0.85,
        ),
      ], t0.add(Duration(milliseconds: 600 * i)));
      await Future<void>.delayed(Duration.zero);
    }

    test('one sure frame of a huge person is not announced', () async {
      await frame(0, 0.90);
      expect(out, isEmpty);
      await frame(1, 0.90);
      expect(out, hasLength(1));
    });
  });

  group('Alert wording', () {
    test('a far pedestrian is not told to slow down now', () {
      expect(
        HazardPhrases.english(HazardType.person,
            range: HazardRange.far, etaSeconds: 5),
        'Pedestrian far ahead, about 5 seconds.',
      );
    });

    test('a mid-range pedestrian: slow down', () {
      expect(
        HazardPhrases.english(HazardType.person, range: HazardRange.mid),
        startsWith('Slow down. Pedestrian'),
      );
    });

    test('close on the road stays urgent', () {
      expect(
        HazardPhrases.english(HazardType.person,
            range: HazardRange.near, urgent: true),
        startsWith('Watch out! Pedestrian'),
      );
    });

    test('Urdu far has no slow-down lead', () {
      final s = HazardPhrases.urdu(HazardType.person, range: HazardRange.far);
      expect(s.contains('رفتار کم کریں'), isFalse);
      expect(
        HazardPhrases.urdu(HazardType.person, range: HazardRange.mid),
        startsWith('رفتار کم کریں۔'),
      );
    });
  });
}
