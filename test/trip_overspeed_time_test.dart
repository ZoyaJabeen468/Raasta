import 'package:flutter_test/flutter_test.dart';

import 'package:raasta/data/models/report_data.dart';
import 'package:raasta/data/models/trip_record.dart';

/// A trip as stored before the M3/M4 merge: only one of the two
/// time-over-limit fields is present.
Map<String, dynamic> oldTrip(String id, {int? overspeed, int? overLimit}) => {
  'id': id,
  'startedAt': DateTime.now().toIso8601String(),
  'durationSeconds': 120,
  'distanceMeters': 2700.0,
  'maxSpeedKph': 80.0,
  'overspeedCount': 1,
  'hazards': const {},
  'overspeedSeconds': ?overspeed,
  'secondsOverLimit': ?overLimit,
};

void main() {
  group('Time over the limit on trips saved before the merge', () {
    test('Zoya-branch trip (overspeedSeconds only) fills both fields', () {
      final t = TripRecord.fromMap(oldTrip('z', overspeed: 73));
      expect(t.overspeedSeconds, 73);
      expect(t.secondsOverLimit, 73);
    });

    test('Amna-branch trip (secondsOverLimit only) fills both fields', () {
      final t = TripRecord.fromMap(oldTrip('a', overLimit: 34));
      expect(t.overspeedSeconds, 34);
      expect(t.secondsOverLimit, 34);
    });

    test('a trip with neither field loads as 0', () {
      final t = TripRecord.fromMap(oldTrip('n'));
      expect(t.overspeedSeconds, 0);
      expect(t.secondsOverLimit, 0);
    });

    test('Speed report counts time over the limit for old trips', () {
      final report = ReportBundle.from([
        TripRecord.fromMap(oldTrip('z', overspeed: 73)),
        TripRecord.fromMap(oldTrip('a', overLimit: 34)),
      ]).speed;
      expect(report.secondsOverLimit, 107);
    });

    test('new trips keep their saved value after a save and load', () {
      final saved = TripRecord(
        id: 'new',
        startedAt: DateTime.now(),
        durationSeconds: 300,
        distanceMeters: 4000,
        hazards: const {},
        maxSpeedKph: 90,
        overspeedCount: 1,
        overspeedSeconds: 41,
        secondsOverLimit: 41,
      );
      final loaded = TripRecord.fromMap(saved.toMap());
      expect(loaded.overspeedSeconds, 41);
      expect(loaded.secondsOverLimit, 41);
    });
  });
}
