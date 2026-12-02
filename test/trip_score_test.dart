import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/models/trip_record.dart';

TripRecord trip({
  int seconds = 1200,
  int overspeeds = 0,
  int overSeconds = 0,
  Map<HazardType, int> hazards = const {},
}) =>
    TripRecord(
      id: 't',
      startedAt: DateTime(2026, 11, 29),
      durationSeconds: seconds,
      distanceMeters: 8000,
      hazards: hazards,
      overspeedCount: overspeeds,
      overspeedSeconds: overSeconds,
    );

void main() {
  group('M7 safety score: how we drove', () {
    test('a clean trip scores 100', () {
      expect(trip().safetyScore, 100);
    });

    test('road hazards do not lower the score', () {
      final t = trip(hazards: {
        HazardType.pothole: 14,
        HazardType.person: 3,
        HazardType.crack: 1,
      });
      expect(t.safetyScore, 100);
      expect(t.hazardCount, 18);
    });

    test('2 overspeeds, 1 minute over in 20 minutes = 88', () {
      // 100 - 2*5 - round(60/1200 * 40) = 100 - 10 - 2
      expect(trip(overspeeds: 2, overSeconds: 60).safetyScore, 88);
    });

    test('a wrong-way warning costs 15', () {
      final t = trip(
        overspeeds: 2,
        overSeconds: 60,
        hazards: {HazardType.wrongWay: 1},
      );
      expect(t.wrongWayCount, 1);
      expect(t.safetyScore, 73);
    });

    test('speeding the whole trip costs the full time penalty', () {
      expect(trip(overspeeds: 1, overSeconds: 1200).safetyScore, 55);
    });

    test('the score never goes below 0', () {
      final t = trip(
        overspeeds: 10,
        overSeconds: 1200,
        hazards: {HazardType.wrongWay: 3},
      );
      expect(t.safetyScore, 0);
    });

    test('a zero-length trip does not divide by zero', () {
      expect(trip(seconds: 0, overspeeds: 1, overSeconds: 5).safetyScore, 95);
    });
  });

  group('M7 saved trips', () {
    test('overspeed time survives save and load', () {
      final back = TripRecord.fromMap(
        trip(overspeeds: 2, overSeconds: 70).toMap(),
      );
      expect(back.overspeedCount, 2);
      expect(back.overspeedSeconds, 70);
      expect(back.safetyScore, 88);
    });

    test('a trip saved before this change loads with 0 seconds', () {
      final old = trip(overspeeds: 1).toMap()..remove('overspeedSeconds');
      final back = TripRecord.fromMap(old);
      expect(back.overspeedSeconds, 0);
      expect(back.safetyScore, 95);
    });
  });
}
