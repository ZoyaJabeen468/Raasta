import 'package:flutter_test/flutter_test.dart';

import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/models/report_data.dart';
import 'package:raasta/data/models/trip_record.dart';

TripRecord trip({
  String id = 't1',
  Map<String, int> signs = const {},
  int speedLimitsRead = 0,
  List<SpeedWarning> warnings = const [],
}) => TripRecord(
  id: id,
  startedAt: DateTime.now(),
  durationSeconds: 600,
  distanceMeters: 5000,
  hazards: const {HazardType.pothole: 1},
  maxSpeedKph: 72,
  overspeedCount: warnings.length,
  signs: signs,
  speedLimitsRead: speedLimitsRead,
  speedWarnings: warnings,
);

void main() {
  group('TripRecord sign log', () {
    test('saves and loads signs, limits and speed warnings', () {
      final original = trip(
        signs: const {'Stop': 2, 'School ahead': 1, 'Speed limit 60': 1},
        speedLimitsRead: 1,
        warnings: const [
          SpeedWarning(limitKph: 60, speedKph: 71.5, limitFromSign: true),
          SpeedWarning(limitKph: 60, speedKph: 66, limitFromSign: false),
        ],
      );

      final loaded = TripRecord.fromMap(original.toMap());

      expect(loaded.signs, {'Stop': 2, 'School ahead': 1, 'Speed limit 60': 1});
      expect(loaded.signCount, 4);
      expect(loaded.speedLimitsRead, 1);
      expect(loaded.speedWarnings, hasLength(2));
      expect(loaded.speedWarnings.first.limitKph, 60);
      expect(loaded.speedWarnings.first.speedKph, 71.5);
      expect(loaded.speedWarnings.first.limitFromSign, isTrue);
      expect(loaded.signLimitWarnings, 1);
    });

    test('trips saved before the sign log still load', () {
      final old = {
        'id': 'old',
        'startedAt': '2026-10-01T10:00:00.000',
        'durationSeconds': 300,
        'distanceMeters': 2000.0,
        'maxSpeedKph': 50.0,
        'overspeedCount': 1,
        'hazards': {'pothole': 2},
      };

      final loaded = TripRecord.fromMap(old);

      expect(loaded.signs, isEmpty);
      expect(loaded.signCount, 0);
      expect(loaded.speedLimitsRead, 0);
      expect(loaded.speedWarnings, isEmpty);
      expect(loaded.overspeedCount, 1);
      expect(loaded.hazardCount, 2);
    });

    test('handles maps as Hive returns them (dynamic keys)', () {
      final stored = <dynamic, dynamic>{
        'id': 'h',
        'startedAt': '2026-11-01T09:00:00.000',
        'hazards': <dynamic, dynamic>{},
        'signs': <dynamic, dynamic>{'Stop': 3},
        'speedWarnings': <dynamic>[
          <dynamic, dynamic>{
            'limitKph': 40,
            'speedKph': 48,
            'limitFromSign': true,
          },
        ],
      };

      final loaded = TripRecord.fromMap(stored);

      expect(loaded.signs, {'Stop': 3});
      expect(loaded.speedWarnings.single.limitKph, 40);
      expect(loaded.speedWarnings.single.speedKph, 48.0);
    });
  });

  group('SpeedReport sign totals', () {
    test('adds signs across trips and ranks the most read', () {
      final report = ReportBundle.from([
        trip(
          id: 'a',
          signs: const {'Stop': 2, 'Slow down': 1},
          speedLimitsRead: 1,
          warnings: const [
            SpeedWarning(limitKph: 40, speedKph: 50, limitFromSign: true),
          ],
        ),
        trip(
          id: 'b',
          signs: const {'Stop': 1, 'School ahead': 3},
          speedLimitsRead: 2,
          warnings: const [
            SpeedWarning(limitKph: 60, speedKph: 65, limitFromSign: false),
          ],
        ),
      ]).speed;

      expect(report.signsRead, 7);
      expect(report.speedLimitsRead, 3);
      expect(report.signLimitWarnings, 1);
      expect(report.topSigns.first.key, anyOf('Stop', 'School ahead'));
      expect(report.topSigns.first.value, 3);
      expect(report.topSigns.map((e) => e.key), contains('Slow down'));
    });

    test('no trips means no sign totals', () {
      final report = ReportBundle.from(const []).speed;
      expect(report.signsRead, 0);
      expect(report.topSigns, isEmpty);
    });
  });
}
