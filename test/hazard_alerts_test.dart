import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/hazard_event.dart';
import 'package:raasta/data/models/hazard_phrases.dart';
import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/services/camera_yolo_detector.dart';
import 'package:raasta/data/services/hazard_detector.dart';

/// Square box of side [size] centred on (cx, cy), all 0-1.
HazardDetection hit(
  HazardType type,
  double conf,
  double cx,
  double cy, {
  double size = 0.06,
}) {
  return HazardDetection(
    type: type,
    confidence: conf,
    left: cx - size / 2,
    top: cy - size / 2,
    right: cx + size / 2,
    bottom: cy + size / 2,
  );
}

void main() {
  late CameraYoloHazardDetector detector;
  late List<HazardDetection> out;
  final t0 = DateTime(2026, 11, 28, 10);

  DateTime at(double seconds) =>
      t0.add(Duration(milliseconds: (seconds * 1000).round()));

  Future<void> frame(double seconds, List<HazardDetection> hits) async {
    detector.debugProcessHits(hits, at(seconds));
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() {
    detector = CameraYoloHazardDetector()..speedKph = 40;
    out = [];
    detector.detections.listen(out.add);
  });

  tearDown(() => detector.dispose());

  group('A8: every confirmed hazard is counted once', () {
    test('three potholes in one frame: three counted, one spoken as a group',
        () async {
      await frame(0, [
        hit(HazardType.pothole, 0.70, 0.25, 0.70),
        hit(HazardType.pothole, 0.65, 0.50, 0.75),
        hit(HazardType.pothole, 0.60, 0.75, 0.70),
      ]);
      expect(out, hasLength(3));
      final spoken = out.where((d) => d.announce).toList();
      expect(spoken, hasLength(1));
      expect(spoken.single.groupCount, 3);
      expect(out.where((d) => !d.announce), hasLength(2));
    });

    test('the same pothole over several frames counts once', () async {
      for (var i = 0; i < 5; i++) {
        await frame(i * 1.2, [
          hit(HazardType.pothole, 0.70, 0.50, 0.60 + i * 0.03),
        ]);
      }
      expect(out, hasLength(1));
    });

    test('a second pothole inside the voice cooldown is counted silently',
        () async {
      await frame(0, [hit(HazardType.pothole, 0.70, 0.30, 0.70)]);
      await frame(2, [hit(HazardType.pothole, 0.70, 0.70, 0.55)]);
      expect(out, hasLength(2));
      expect(out[0].announce, isTrue);
      expect(out[1].announce, isFalse);
    });

    test('a pothole and a person both speak (separate voice slots)', () async {
      await frame(0, [
        hit(HazardType.pothole, 0.70, 0.30, 0.75),
        hit(HazardType.person, 0.70, 0.70, 0.50),
      ]);
      expect(out.where((d) => d.announce).map((d) => d.type).toSet(),
          {HazardType.pothole, HazardType.person});
    });
  });

  group('A7: nearby small hazards stay separate', () {
    test('two small potholes 0.08 apart are two hazards', () async {
      await frame(0, [hit(HazardType.pothole, 0.75, 0.40, 0.60, size: 0.04)]);
      await frame(1, [
        hit(HazardType.pothole, 0.75, 0.40, 0.60, size: 0.04),
        hit(HazardType.pothole, 0.60, 0.48, 0.60, size: 0.04),
      ]);
      expect(out, hasLength(2));
    });

    test('a big near pothole that moves 0.1 is still the same one', () async {
      await frame(0, [hit(HazardType.pothole, 0.75, 0.50, 0.60, size: 0.20)]);
      // Track lost for a moment, then seen again lower in the frame.
      await frame(8, [hit(HazardType.pothole, 0.75, 0.50, 0.70, size: 0.20)]);
      expect(out, hasLength(1));
    });
  });

  group('C2: animals need two frames', () {
    test('a cow in one ordinary frame is not reported', () async {
      await frame(0, [hit(HazardType.cow, 0.65, 0.50, 0.55, size: 0.12)]);
      expect(out, isEmpty);
    });

    test('a cow seen in two frames is reported', () async {
      await frame(0, [hit(HazardType.cow, 0.65, 0.50, 0.55, size: 0.12)]);
      await frame(1.2, [hit(HazardType.cow, 0.66, 0.51, 0.57, size: 0.12)]);
      expect(out.map((d) => d.type), [HazardType.cow]);
    });

    test('a very sure single frame is enough', () async {
      await frame(0, [hit(HazardType.cow, 0.85, 0.50, 0.55, size: 0.12)]);
      expect(out.map((d) => d.type), [HazardType.cow]);
    });

    test('a sure pothole (0.55+) needs only one frame', () async {
      await frame(0, [hit(HazardType.pothole, 0.60, 0.50, 0.70)]);
      expect(out, hasLength(1));
    });

    test('a weak pothole (0.50) needs two frames when slow', () async {
      // At 20 km/h and above it goes on the first frame (D1).
      detector.speedKph = 10;
      await frame(0, [hit(HazardType.pothole, 0.50, 0.50, 0.70)]);
      expect(out, isEmpty);
      await frame(1, [hit(HazardType.pothole, 0.50, 0.50, 0.70)]);
      expect(out, hasLength(1));
    });
  });

  group('A5: overlay', () {
    test('up to 8 boxes are drawn', () {
      expect(CameraYoloHazardDetector.maxOverlayBoxes, 8);
    });
  });

  group('A6: grouped phrases', () {
    test('single phrases are unchanged', () {
      expect(
        HazardPhrases.english(HazardType.pothole, range: HazardRange.far),
        'Pothole far ahead.',
      );
      expect(
        HazardPhrases.english(HazardType.cow, etaSeconds: 4),
        'Slow down. Cow on the road ahead, about 4 seconds.',
      );
      expect(HazardPhrases.urdu(HazardType.pothole), 'آگے گڑھا ہے۔');
    });

    test('groups use the count and the plural', () {
      expect(
        HazardPhrases.english(HazardType.pothole, count: 3, etaSeconds: 5),
        '3 potholes ahead, about 5 seconds.',
      );
      expect(
        HazardPhrases.english(HazardType.cow, count: 2),
        'Slow down. 2 cows on the road ahead.',
      );
      expect(
        HazardPhrases.english(HazardType.person, count: 2),
        'Slow down. 2 pedestrians ahead.',
      );
      expect(HazardPhrases.urdu(HazardType.pothole, count: 3), 'آگے 3 گڑھے ہیں۔');
      expect(
        HazardPhrases.urdu(HazardType.goat, count: 2),
        'رفتار کم کریں۔ آگے 2 بکریاں ہیں۔',
      );
    });

    test('the alert card says the same as the voice', () {
      final event = HazardEvent(
        type: HazardType.speedBump,
        at: DateTime(2026),
        confidence: 0.7,
        speedKph: 40,
        range: HazardRange.mid,
        etaSeconds: 3,
        groupCount: 2,
      );
      expect(event.bannerLine, 'Slow down. 2 speed bumps ahead, about 3 seconds.');
    });
  });
}
