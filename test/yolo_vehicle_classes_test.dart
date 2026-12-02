import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/models/vehicle_observation.dart';
import 'package:raasta/data/services/yolo_m2_interpreter.dart';

/// One fake anchor: box in input pixels plus one class score.
class _Anchor {
  const _Anchor(this.cx, this.cy, this.w, this.h, this.cls, this.score);
  final double cx, cy, w, h;
  final int cls;
  final double score;
}

/// Channels-first head [1, 4 + classes, anchors], as the exports produce.
YoloPostProcessData _head(int classes, List<_Anchor> anchors) {
  final channels = 4 + classes;
  final n = anchors.length;
  final out = Float32List(channels * n);
  for (var a = 0; a < n; a++) {
    final x = anchors[a];
    out[0 * n + a] = x.cx;
    out[1 * n + a] = x.cy;
    out[2 * n + a] = x.w;
    out[3 * n + a] = x.h;
    out[(4 + x.cls) * n + a] = x.score;
  }
  return YoloPostProcessData(
    output: out,
    outShape: [1, channels, n],
    frameW: 640,
    frameH: 640,
    roiOffsetY: 0,
    gain: 1,
    padX: 0,
    padY: 0,
    inputSize: 640,
  );
}

void main() {
  group('class count', () {
    test('reads Pass 6, Pass 5 and legacy heads', () {
      expect(YoloM2Interpreter.classCountFromOutShape([1, 23, 8400]), 19);
      expect(YoloM2Interpreter.classCountFromOutShape([1, 15, 8400]), 11);
      expect(YoloM2Interpreter.classCountFromOutShape([1, 12, 8400]), 8);
      expect(YoloM2Interpreter.classCountFromOutShape([1, 8400, 23]), 19);
      expect(YoloM2Interpreter.classCountFromOutShape([1, 30, 8400]), isNull);
    });

    test('only the 19- and 20-class heads have vehicles', () {
      expect(YoloM2Interpreter.hasVehicleClasses([1, 23, 8400]), isTrue);
      expect(YoloM2Interpreter.hasVehicleClasses([1, 24, 3549]), isTrue);
      expect(YoloM2Interpreter.hasVehicleClasses([1, 15, 8400]), isFalse);
    });

    test('reads the Pass 7 head (20 classes)', () {
      expect(YoloM2Interpreter.classCountFromOutShape([1, 24, 3549]), 20);
      expect(YoloM2Interpreter.typeForClass(19, 20), isNotNull);
      expect(YoloM2Interpreter.typeForClass(19, 19), isNull);
    });
  });

  group('class ids', () {
    test('hazard ids keep their meaning on the 19-class model', () {
      expect(YoloM2Interpreter.typeForClass(0, 19), HazardType.pothole);
      expect(YoloM2Interpreter.typeForClass(3, 19), HazardType.person);
      expect(YoloM2Interpreter.typeForClass(10, 19), HazardType.goat);
    });

    test('vehicle ids are never hazards', () {
      for (var id = 11; id <= 18; id++) {
        expect(YoloM2Interpreter.typeForClass(id, 19), isNull);
      }
    });

    test('odd vehicle ids are front, even ids are rear', () {
      const front = VehicleFacing.front;
      const rear = VehicleFacing.rear;
      final expected = [front, rear, front, rear, front, rear, front, rear];
      for (var i = 0; i < 8; i++) {
        expect(YoloM2Interpreter.facingForClass(11 + i, 19), expected[i]);
      }
      expect(YoloM2Interpreter.facingForClass(5, 19), isNull);
      expect(YoloM2Interpreter.facingForClass(15, 11), isNull);
    });
  });

  group('postprocess', () {
    test('19-class output gives vehicles and keeps hazards', () {
      final r = YoloM2Interpreter.postprocessStatic(
        _head(19, const [
          _Anchor(160, 400, 80, 60, 15, 0.80), // four_wheeler_front, left
          _Anchor(480, 400, 80, 60, 16, 0.70), // four_wheeler_rear, right
          _Anchor(320, 520, 120, 50, 0, 0.75), // pothole
        ]),
      );
      expect(r.hasVehicleClasses, isTrue);
      expect(r.vehicles, hasLength(2));
      final front = r.vehicles.firstWhere(
        (v) => v.facing == VehicleFacing.front,
      );
      expect(front.centerX, closeTo(0.25, 0.01));
      expect(front.confidence, closeTo(0.80, 1e-6));
      expect(r.hits.map((h) => h.type), [HazardType.pothole]);
    });

    test('a car is not reported as a hazard', () {
      final r = YoloM2Interpreter.postprocessStatic(
        _head(19, const [_Anchor(320, 400, 100, 80, 17, 0.90)]),
      );
      expect(r.hits, isEmpty);
      expect(r.vehicles.single.facing, VehicleFacing.front);
      expect(r.peakLabel, '-');
    });

    test('front and rear on the same car keep the stronger box', () {
      final r = YoloM2Interpreter.postprocessStatic(
        _head(19, const [
          _Anchor(320, 400, 100, 80, 15, 0.60),
          _Anchor(322, 402, 100, 80, 16, 0.85),
        ]),
      );
      expect(r.vehicles.single.facing, VehicleFacing.rear);
    });

    test('weak vehicle boxes are dropped', () {
      final r = YoloM2Interpreter.postprocessStatic(
        _head(19, const [_Anchor(320, 400, 100, 80, 15, 0.30)]),
      );
      expect(r.vehicles, isEmpty);
    });

    test('Pass 7 (20 classes): the general animal is an unsure animal', () {
      final r = YoloM2Interpreter.postprocessStatic(
        _head(20, const [
          _Anchor(320, 500, 120, 90, 19, 0.70), // general "animal"
          _Anchor(160, 400, 80, 60, 16, 0.80), // four_wheeler_rear
        ]),
      );
      expect(r.hasVehicleClasses, isTrue);
      expect(r.vehicles.single.facing, VehicleFacing.rear);
      final animal = r.hits.single;
      expect(animal.unsureAnimal, isTrue);
      expect(YoloM2Interpreter.isAnimal(animal.type), isTrue);
    });

    test('Pass 7: a sure cow stays a cow, class 19 is never a vehicle', () {
      final r = YoloM2Interpreter.postprocessStatic(
        _head(20, const [_Anchor(320, 500, 120, 90, 4, 0.85)]),
      );
      expect(r.hits.single.type, HazardType.cow);
      expect(r.hits.single.unsureAnimal, isFalse);
      expect(r.vehicles, isEmpty);
      expect(YoloM2Interpreter.facingForClass(19, 20), isNull);
    });

    test('a rider over a weak (0.30) motorbike box is not a pedestrian', () {
      final r = YoloM2Interpreter.postprocessStatic(
        _head(19, const [
          _Anchor(320, 380, 60, 140, 3, 0.70), // person (rider)
          _Anchor(320, 440, 70, 110, 12, 0.30), // two_wheeler_rear, weak
        ]),
      );
      expect(r.hits, isEmpty);
      // Too weak for M6: wrong-way never sees it.
      expect(r.vehicles, isEmpty);
    });

    test('a pedestrian away from a weak motorbike is kept', () {
      final r = YoloM2Interpreter.postprocessStatic(
        _head(19, const [
          _Anchor(150, 380, 60, 140, 3, 0.70), // person, walking
          _Anchor(480, 440, 70, 110, 12, 0.30), // motorbike elsewhere
        ]),
      );
      expect(r.hits.single.type, HazardType.person);
    });

    test('a weak car box does not hide a person', () {
      final r = YoloM2Interpreter.postprocessStatic(
        _head(19, const [
          _Anchor(320, 380, 60, 140, 3, 0.70), // person
          _Anchor(320, 440, 70, 110, 16, 0.30), // four_wheeler_rear, weak
        ]),
      );
      expect(r.hits.single.type, HazardType.person);
    });

    test('11-class output still works and has no vehicles', () {
      final r = YoloM2Interpreter.postprocessStatic(
        _head(11, const [_Anchor(320, 520, 120, 50, 0, 0.75)]),
      );
      expect(r.hasVehicleClasses, isFalse);
      expect(r.vehicles, isEmpty);
      expect(r.hits.single.type, HazardType.pothole);
    });
  });
}
