import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/services/hazard_map.dart';

class _MemoryStore implements HazardMapStore {
  final Map<String, Map<String, dynamic>> data = {};

  @override
  List<Map<dynamic, dynamic>> loadAll() => data.values.toList();

  @override
  Future<void> put(String id, Map<String, dynamic> value) async =>
      data[id] = Map.of(value);

  @override
  Future<void> delete(String id) async => data.remove(id);
}

// A straight road going north. 0.0009° latitude ≈ 100 m.
const lat0 = 31.5000;
const lng0 = 74.3000;
double north(double meters) => lat0 + meters / 111195.0;

void main() {
  late _MemoryStore store;
  late HazardMap map;
  final day = DateTime(2026, 12, 1, 9);

  setUp(() async {
    store = _MemoryStore();
    map = HazardMap(store);
    await map.load(day);
    map.startTrip();
  });

  Future<void> see(HazardType type, double atMeters,
          {double conf = 0.7, double heading = 0, DateTime? at}) =>
      map.record(
        type: type,
        confidence: conf,
        latitude: north(atMeters),
        longitude: lng0,
        headingDegrees: heading,
        at: at ?? day,
      );

  HazardAhead? warnAt(double atMeters, {double heading = 0, double kph = 40}) =>
      map.nextWarning(
        latitude: north(atMeters),
        longitude: lng0,
        headingDegrees: heading,
        speedKph: kph,
      );

  group('Maths', () {
    test('100 m north is 100 m, bearing 0', () {
      expect(HazardMap.distanceMeters(lat0, lng0, north(100), lng0),
          closeTo(100, 0.5));
      expect(HazardMap.bearingDegrees(lat0, lng0, north(100), lng0),
          closeTo(0, 0.01));
    });

    test('angles wrap around north', () {
      expect(HazardMap.angleBetween(350, 10), 20);
      expect(HazardMap.angleBetween(90, 270), 180);
    });

    test('a point moved 10 m ahead is 10 m away', () {
      final p = HazardMap.offsetPoint(lat0, lng0, 90, 10);
      expect(HazardMap.distanceMeters(lat0, lng0, p.lat, p.lng),
          closeTo(10, 0.01));
    });
  });

  group('Saving', () {
    test('a pothole is saved 10 m ahead of the car', () async {
      await see(HazardType.pothole, 0);
      expect(map.length, 1);
      final h = map.items.single;
      expect(HazardMap.distanceMeters(lat0, lng0, h.latitude, h.longitude),
          closeTo(HazardMap.cameraLeadMeters, 0.5));
    });

    test('people, animals, cracks and weak boxes are not saved', () async {
      await see(HazardType.person, 0);
      await see(HazardType.cow, 0);
      await see(HazardType.crack, 0);
      await see(HazardType.pothole, 0, conf: 0.45);
      expect(map.length, 0);
    });

    test('nothing is saved without a direction of travel', () async {
      await map.record(
        type: HazardType.pothole,
        confidence: 0.8,
        latitude: lat0,
        longitude: lng0,
        headingDegrees: null,
        at: day,
      );
      expect(map.length, 0);
    });

    test('a weak re-sighting (0.45) still counts as seen', () async {
      await see(HazardType.pothole, 0);
      await see(HazardType.pothole, 3, conf: 0.45);
      expect(map.length, 1);
      expect(map.items.single.seenCount, 2);
    });

    test('seen again within 15 m is counted, not saved twice', () async {
      await see(HazardType.pothole, 0);
      await see(HazardType.pothole, 8);
      expect(map.length, 1);
      expect(map.items.single.seenCount, 2);
    });

    test('a bump and a pothole at the same spot are two hazards', () async {
      await see(HazardType.pothole, 0);
      await see(HazardType.speedBump, 0);
      expect(map.length, 2);
    });

    test('saved hazards survive a restart', () async {
      await see(HazardType.speedBump, 0);
      final again = HazardMap(store);
      await again.load(day);
      expect(again.length, 1);
      expect(again.items.single.type, HazardType.speedBump);
    });
  });

  group('Warning on the next drive', () {
    setUp(() async {
      await see(HazardType.pothole, 200); // saved at ~210 m
      map.startTrip(); // a later drive
    });

    test('warns once it is within reach ahead', () {
      expect(warnAt(0), isNull); // 210 m: too far at 40 km/h
      final w = warnAt(100);
      expect(w, isNotNull);
      expect(w!.distanceMeters, closeTo(110, 2));
      expect(w.hazard.type, HazardType.pothole);
    });

    test('warns only once per trip', () {
      expect(warnAt(100), isNotNull);
      expect(warnAt(120), isNull);
    });

    test('driving the other way does not warn', () {
      // Coming south towards it from 300 m: it is ahead, but saved going north.
      expect(warnAt(300, heading: 180), isNull);
    });

    test('a hazard behind the car does not warn', () {
      expect(warnAt(300), isNull);
    });

    test('a hazard on a parallel road 30 m to the side does not warn', () {
      // Car on a road 30 m east of the saved one, driving north.
      final w = map.nextWarning(
        latitude: north(100),
        longitude: lng0 + 30 / (111195.0 * 0.8526), // cos(31.5°)
        headingDegrees: 0,
        speedKph: 40,
      );
      expect(w, isNull);
    });

    test('nothing when stopped or without a heading', () {
      expect(warnAt(100, kph: 2), isNull);
      expect(
        map.nextWarning(
          latitude: north(100),
          longitude: lng0,
          headingDegrees: null,
          speedKph: 40,
        ),
        isNull,
      );
    });
  });

  group('Forgetting repaired hazards', () {
    Future<void> drivePast({required bool cameraSeesIt, required DateTime t}) async {
      // Approach from 170 m to 260 m (the hazard is at ~210 m).
      for (var m = 170.0; m <= 260; m += 10) {
        final now = t.add(Duration(seconds: ((m - 170) / 10).round()));
        if (cameraSeesIt && m == 200) {
          await see(HazardType.pothole, 200, at: now);
        }
        await map.updatePasses(
          latitude: north(m),
          longitude: lng0,
          headingDegrees: 0,
          cameraOn: true,
          now: now,
        );
      }
    }

    setUp(() async {
      await see(HazardType.pothole, 200);
    });

    test('seen again on the pass: kept, misses reset', () async {
      map.startTrip();
      await drivePast(cameraSeesIt: true, t: day.add(const Duration(days: 1)));
      expect(map.length, 1);
      expect(map.items.single.missCount, 0);
    });

    test('not seen on three passes in a row: removed (repaired)', () async {
      for (var trip = 1; trip <= 2; trip++) {
        map.startTrip();
        await drivePast(cameraSeesIt: false, t: day.add(Duration(days: trip)));
        expect(map.items.single.missCount, trip);
      }
      map.startTrip();
      await drivePast(cameraSeesIt: false, t: day.add(const Duration(days: 3)));
      expect(map.length, 0);
      expect(store.data, isEmpty);
    });

    test('a sighting in between resets the misses', () async {
      map.startTrip();
      await drivePast(cameraSeesIt: false, t: day.add(const Duration(days: 1)));
      map.startTrip();
      await drivePast(cameraSeesIt: true, t: day.add(const Duration(days: 2)));
      map.startTrip();
      await drivePast(cameraSeesIt: false, t: day.add(const Duration(days: 3)));
      expect(map.length, 1);
      expect(map.items.single.missCount, 1);
    });

    test('camera off: a pass is not a miss', () async {
      map.startTrip();
      for (var m = 170.0; m <= 260; m += 10) {
        await map.updatePasses(
          latitude: north(m),
          longitude: lng0,
          headingDegrees: 0,
          cameraOn: false,
          now: day.add(const Duration(days: 1)),
        );
      }
      expect(map.items.single.missCount, 0);
    });

    test('not seen for 60 days: removed on load', () async {
      final later = HazardMap(store);
      await later.load(day.add(const Duration(days: 61)));
      expect(later.length, 0);
    });
  });
}
