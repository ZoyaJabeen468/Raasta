import 'package:flutter_test/flutter_test.dart';

import 'package:raasta/data/models/traffic_sign.dart';

void main() {
  group('TrafficSign.fromClassId', () {
    test('maps model class ids', () {
      expect(TrafficSign.fromClassId(0), TrafficSign.speedLimit);
      expect(TrafficSign.fromClassId(18), TrafficSign.stop);
    });

    test('out-of-range ids are null', () {
      expect(TrafficSign.fromClassId(-1), isNull);
      expect(TrafficSign.fromClassId(24), isNull);
    });

    test('has exactly 24 classes', () {
      expect(TrafficSign.values.length, TrafficSign.numClasses);
    });
  });

  group('actions', () {
    test('stop speaks, no_parking shows, bus_stop is ignored', () {
      expect(TrafficSign.stop.action, SignAction.speak);
      expect(TrafficSign.noParking.action, SignAction.show);
      expect(TrafficSign.busStop.action, SignAction.ignore);
    });

    test('speed_limit is a silent speed-limit candidate sent to OCR', () {
      expect(TrafficSign.speedLimit.action, SignAction.ignore);
      expect(TrafficSign.speedLimit.isSpeedLimitCandidate, isTrue);
      expect(TrafficSign.speedLimit.wantsOcr, isTrue);
      expect(TrafficSign.busStop.wantsOcr, isFalse);
      expect(TrafficSign.stop.isSpeedLimitCandidate, isFalse);
    });

    test('class 0 is the generic v3 speed_limit class', () {
      expect(TrafficSign.speedLimit.classLabel, 'speed_limit');
      expect(TrafficSign.fromModel(0, 22), TrafficSign.speedLimit);
    });

    test('only the four light classes count as traffic lights', () {
      final lights = TrafficSign.values.where((s) => s.isTrafficLight).toSet();
      expect(lights, {
        TrafficSign.redLight,
        TrafficSign.yellowLight,
        TrafficSign.greenLight,
        TrafficSign.trafficLight,
      });
    });
  });
}
