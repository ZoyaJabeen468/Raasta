import 'package:flutter_test/flutter_test.dart';

import 'package:raasta/data/models/sign_detection.dart';
import 'package:raasta/data/models/traffic_sign.dart';
import 'package:raasta/data/services/sign_confirmer.dart';

SignDetection hit(TrafficSign sign, {double conf = 0.9, DateTime? at}) =>
    SignDetection(
      sign: sign,
      confidence: conf,
      left: 0.4,
      top: 0.2,
      right: 0.5,
      bottom: 0.3,
      at: at ?? DateTime(2026),
    );

void main() {
  final t0 = DateTime(2026, 1, 1, 12);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

  group('SignConfirmer', () {
    test('confirms only after 3 consecutive frames', () {
      final c = SignConfirmer();
      expect(c.add([hit(TrafficSign.stop)], at(0)), isNull);
      expect(c.add([hit(TrafficSign.stop)], at(1)), isNull);
      expect(c.add([hit(TrafficSign.stop)], at(2))?.sign, TrafficSign.stop);
    });

    test('a missed frame resets the streak', () {
      final c = SignConfirmer();
      c.add([hit(TrafficSign.stop)], at(0));
      c.add([hit(TrafficSign.stop)], at(1));
      c.add([], at(2));
      expect(c.add([hit(TrafficSign.stop)], at(3)), isNull);
    });

    test('same sign is not confirmed again within the cooldown', () {
      final c = SignConfirmer();
      for (var i = 0; i < 3; i++) {
        c.add([hit(TrafficSign.stop)], at(i));
      }
      for (var i = 3; i < 6; i++) {
        expect(c.add([hit(TrafficSign.stop)], at(i)), isNull);
      }
      // Sign leaves view, then is seen again 20+ s after the first confirm.
      c.add([], at(6));
      c.add([hit(TrafficSign.stop)], at(21));
      c.add([hit(TrafficSign.stop)], at(22));
      expect(c.add([hit(TrafficSign.stop)], at(23))?.sign, TrafficSign.stop);
    });

    test('low confidence and plain ignore classes never confirm', () {
      final c = SignConfirmer();
      for (var i = 0; i < 5; i++) {
        expect(
          c.add([
            hit(TrafficSign.stop, conf: 0.4),
            hit(TrafficSign.busStop),
          ], at(i)),
          isNull,
        );
      }
    });

    test('speed-limit candidate confirms (for OCR)', () {
      final c = SignConfirmer();
      c.add([hit(TrafficSign.speedLimit)], at(0));
      c.add([hit(TrafficSign.speedLimit)], at(1));
      expect(c.add([hit(TrafficSign.speedLimit)], at(2))?.sign, TrafficSign.speedLimit);
    });

    test('spoken signs win over shown signs and the candidate', () {
      final c = SignConfirmer();
      List<SignDetection> frame() => [
        hit(TrafficSign.speedLimit, conf: 0.99),
        hit(TrafficSign.noParking, conf: 0.95),
        hit(TrafficSign.stop, conf: 0.7),
      ];
      c.add(frame(), at(0));
      c.add(frame(), at(1));
      expect(c.add(frame(), at(2))?.sign, TrafficSign.stop);
    });
  });

  group('OcrGate', () {
    test('one job at a time', () {
      final g = OcrGate();
      expect(g.tryBegin(TrafficSign.stop, at(0)), isTrue);
      expect(g.tryBegin(TrafficSign.noParking, at(0)), isFalse);
      g.end();
      expect(g.tryBegin(TrafficSign.noParking, at(1)), isTrue);
    });

    test('same sign at most once per 10 s', () {
      final g = OcrGate();
      expect(g.tryBegin(TrafficSign.speedLimit, at(0)), isTrue);
      g.end();
      expect(g.tryBegin(TrafficSign.speedLimit, at(9)), isFalse);
      expect(g.tryBegin(TrafficSign.speedLimit, at(10)), isTrue);
    });

    test('plain ignore classes are never read', () {
      final g = OcrGate();
      expect(g.tryBegin(TrafficSign.busStop, at(0)), isFalse);
      expect(g.isBusy, isFalse);
    });

    test('scene scan shares the one-job lock with sign crops', () {
      final g = OcrGate();
      expect(g.tryBeginScene(), isTrue);
      expect(g.tryBegin(TrafficSign.stop, at(0)), isFalse);
      expect(g.tryBeginScene(), isFalse);
      g.end();
      expect(g.tryBegin(TrafficSign.stop, at(0)), isTrue);
      expect(g.tryBeginScene(), isFalse);
    });
  });

  group('TextSignConfirmer', () {
    test('one read is not enough, two within the window confirm', () {
      final c = TextSignConfirmer();
      expect(c.add('school', at(0)), isFalse);
      expect(c.add('school', at(4)), isTrue);
    });

    test('reads further apart than the window do not confirm', () {
      final c = TextSignConfirmer();
      expect(c.add('school', at(0)), isFalse);
      expect(c.add('school', at(13)), isFalse);
      expect(c.add('school', at(17)), isTrue);
    });

    test('different phrases are counted separately', () {
      final c = TextSignConfirmer();
      expect(c.add('school', at(0)), isFalse);
      expect(c.add('slow', at(4)), isFalse);
      expect(c.add('slow', at(8)), isTrue);
    });

    test('a crop with full weight confirms at once', () {
      final c = TextSignConfirmer();
      expect(c.add('slow', at(0), weight: c.requiredHits), isTrue);
    });

    test('a confirmed phrase is not repeated within the cooldown', () {
      final c = TextSignConfirmer();
      c.add('stop', at(0));
      expect(c.add('stop', at(4)), isTrue);
      expect(c.add('stop', at(8)), isFalse);
      expect(c.add('stop', at(12)), isFalse);
      expect(c.add('stop', at(35)), isFalse);
      expect(c.add('stop', at(39)), isTrue);
    });

    test('reset clears hits and cooldowns', () {
      final c = TextSignConfirmer();
      c.add('stop', at(0));
      c.add('stop', at(4));
      c.reset();
      expect(c.add('stop', at(5)), isFalse);
      expect(c.add('stop', at(6)), isTrue);
    });
  });
}
