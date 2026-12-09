import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/hazard_phrases.dart';
import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/services/camera_yolo_detector.dart';
import 'package:raasta/data/services/hazard_detector.dart';
import 'package:raasta/data/services/road_zone.dart';
import 'package:raasta/data/services/yolo_m2_interpreter.dart';

/// Fixes from Zoya's review of video test 3 (2026-12-01).
void main() {
  group('A1: animal gates', () {
    test('cow, goat and buffalo need 0.45, cat keeps 0.65', () {
      expect(YoloM2Interpreter.thresholdFor(HazardType.cow), 0.45);
      expect(YoloM2Interpreter.thresholdFor(HazardType.goat), 0.45);
      expect(YoloM2Interpreter.thresholdFor(HazardType.buffalo), 0.45);
      expect(YoloM2Interpreter.thresholdFor(HazardType.cat), 0.65);
    });
  });

  group('A2 / A3: summed animal scores', () {
    test('split between look-alikes still counts as an unsure animal', () {
      // cow 0.30 + goat 0.25 + horse 0.10
      final a = YoloM2Interpreter.animalScore(0.30, 0.65);
      expect(a.score, closeTo(0.65, 1e-9));
      expect(a.unsure, isTrue);
    });

    test('a sure cow stays a cow', () {
      final a = YoloM2Interpreter.animalScore(0.80, 0.86);
      expect(a.score, 0.80);
      expect(a.unsure, isFalse);
    });

    test('a weak cow with no help from other animals stays weak', () {
      final a = YoloM2Interpreter.animalScore(0.30, 0.40);
      expect(a.score, 0.30);
      expect(a.unsure, isTrue);
    });
  });

  group('A3: wording for an unsure animal', () {
    test('English says Animal, same sentence shape', () {
      expect(
        HazardPhrases.english(HazardType.goat,
            range: HazardRange.far, unsureAnimal: true),
        'Animal on the road far ahead.',
      );
      expect(
        HazardPhrases.english(HazardType.goat, range: HazardRange.far),
        'Goat on the road far ahead.',
      );
    });

    test('Urdu says جانور', () {
      final s = HazardPhrases.urdu(HazardType.horse,
          range: HazardRange.far, unsureAnimal: true);
      expect(s, contains('جانور'));
      expect(s.contains('گھوڑا'), isFalse);
    });
  });

  group('B: icons', () {
    test('large animals no longer share the paw', () {
      expect(HazardType.cow.emoji, '🐄');
      expect(HazardType.buffalo.emoji, '🐃');
      expect(HazardType.goat.emoji, '🐐');
      expect(HazardType.cat.emoji, '🐈');
      expect(HazardType.pothole.emoji, isNull);
      expect(HazardType.person.emoji, isNull);
    });
  });

  group('Detector timing', () {
    late CameraYoloHazardDetector detector;
    late List<HazardDetection> out;
    final t0 = DateTime(2026, 12, 1, 18);

    setUp(() {
      detector = CameraYoloHazardDetector()..speedKph = 40;
      out = [];
      detector.detections.listen(out.add);
    });
    tearDown(() => detector.dispose());

    Future<void> frame(double s, List<HazardDetection> hits) async {
      detector.debugProcessHits(
          hits, t0.add(Duration(milliseconds: (s * 1000).round())));
      await Future<void>.delayed(Duration.zero);
    }

    HazardDetection box(
      HazardType type,
      double conf,
      double cx, {
      double cy = 0.75,
      double size = 0.10,
      HazardRange range = HazardRange.mid,
      bool unsure = false,
    }) =>
        HazardDetection(
          type: type,
          confidence: conf,
          range: range,
          unsureAnimal: unsure,
          left: cx - size / 2,
          top: cy - size / 2,
          right: cx + size / 2,
          bottom: cy + size / 2,
        );

    test('A4: a close animal on the road is announced on one frame', () async {
      await frame(0, [
        box(HazardType.goat, 0.50, 0.50, cy: 0.80, range: HazardRange.near),
      ]);
      expect(out, hasLength(1));
    });

    test('a far animal still needs two frames', () async {
      await frame(0, [box(HazardType.cow, 0.50, 0.50, range: HazardRange.far)]);
      expect(out, isEmpty);
      await frame(1, [box(HazardType.cow, 0.50, 0.50, range: HazardRange.far)]);
      expect(out, hasLength(1));
    });

    test('A3: cow then goat on the same spot is an unsure animal', () async {
      await frame(0, [box(HazardType.cow, 0.50, 0.50, range: HazardRange.far)]);
      await frame(1, [box(HazardType.goat, 0.50, 0.50, range: HazardRange.far)]);
      expect(out, hasLength(1));
      expect(out.single.unsureAnimal, isTrue);
    });

    test('D1: a pothole at 40 km/h goes on the first frame', () async {
      await frame(0, [box(HazardType.pothole, 0.45, 0.50)]);
      expect(out, hasLength(1));
    });

    test('D1: below 20 km/h a weak pothole still needs two frames', () async {
      detector.speedKph = 10;
      await frame(0, [box(HazardType.pothole, 0.45, 0.50)]);
      expect(out, isEmpty);
    });

    test('D2: a weak crack at speed still needs two frames', () async {
      await frame(0, [box(HazardType.crack, 0.50, 0.50)]);
      expect(out, isEmpty);
    });

    test('C1: a group that grows to three speaks as a crowd', () async {
      await frame(0, [
        box(HazardType.person, 0.70, 0.30),
        box(HazardType.person, 0.70, 0.50),
      ]);
      final first = out.where((d) => d.announce).toList();
      expect(first.single.groupCount, 2);

      // One second later a third person appears; the first two are not
      // seen in this frame but were seen within the 2 s window.
      await frame(1, [box(HazardType.person, 0.70, 0.72)]);
      final spoken = out.where((d) => d.announce).toList();
      expect(spoken, hasLength(2));
      expect(spoken.last.groupCount, greaterThanOrEqualTo(RoadZone.crowdSize));
    });
  });

  group('C2: crowd rule', () {
    test('inside a crowd one person speaks from 60%', () {
      expect(RoadZone.crowdSingleMinConfidence, 0.60);
      final alert = RoadZone.decide(
        type: HazardType.person,
        placement: Placement.onRoad,
        range: HazardRange.mid,
        etaSeconds: null,
        speedKph: 40,
        groupCount: 1,
        confidence: 0.65,
        crowdInView: true,
      );
      expect(alert, isNot(LifeAlert.silent));
    });
  });
}
