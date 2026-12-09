import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:raasta/data/local/local_store.dart';
import 'package:raasta/data/models/driver_details.dart';
import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/models/trip_record.dart';
import 'package:raasta/data/services/cloud_sync.dart';

/// In-memory cloud that can be switched "offline".
class FakeCloud implements CloudBackend {
  final docs = <String, Map<String, dynamic>>{};
  bool online = true;
  int puts = 0;

  String _k(String uid, String c, String id) => '$uid/$c/$id';

  void _net() {
    if (!online) throw const SocketException('offline');
  }

  @override
  Future<void> put(
      String uid, String collection, String id, Map<String, dynamic> data) async {
    _net();
    puts++;
    docs[_k(uid, collection, id)] = Map.of(data);
  }

  @override
  Future<void> delete(String uid, String collection, String id) async {
    _net();
    docs.remove(_k(uid, collection, id));
  }

  @override
  Future<Map<String, Map<String, dynamic>>> all(
      String uid, String collection) async {
    _net();
    final prefix = '$uid/$collection/';
    return {
      for (final e in docs.entries)
        if (e.key.startsWith(prefix)) e.key.substring(prefix.length): e.value,
    };
  }

  @override
  Future<void> wipe(String uid) async {
    _net();
    docs.removeWhere((k, _) => k.startsWith('$uid/'));
  }
}

TripRecord _trip(String id, {int potholes = 2}) => TripRecord(
      id: id,
      startedAt: DateTime(2026, 12, 4, 9),
      durationSeconds: 600,
      distanceMeters: 5000,
      maxSpeedKph: 55,
      overspeedCount: 0,
      overspeedSeconds: 0,
      hazards: {HazardType.pothole: potholes},
    );

Future<void> _wipeLocal(LocalStore s, String uid) async {
  await s.restoring(() async {
    await s.clearTrips(uid);
    await s.clearDriverDetails(uid);
    for (final h in s.savedHazards()) {
      await s.deleteSavedHazard(h['id'] as String);
    }
  });
  await s.clearSyncQueue(uid);
}

void main() {
  const uid = 'user-1';
  final store = LocalStore.instance;
  late FakeCloud cloud;
  late CloudSync sync;

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('raasta_sync_test');
    await store.initAt(dir.path);
  });

  setUp(() async {
    await _wipeLocal(store, uid);
    cloud = FakeCloud();
    sync = CloudSync(store: store, backend: cloud, enabled: true);
    store.syncUserId = uid;
  });

  tearDownAll(() async => Hive.close());

  test('a trip saved offline stays queued and uploads when online', () async {
    cloud.online = false;
    await store.saveTrip(uid, _trip('t1'));
    expect(store.pendingSyncCount(uid), 1);
    expect(await sync.push(uid), 0);
    expect(store.pendingSyncCount(uid), 1, reason: 'kept for the next try');

    cloud.online = true;
    expect(await sync.push(uid), 1);
    expect(store.pendingSyncCount(uid), 0);
    expect(cloud.docs['$uid/trips/t1']?['id'], 't1');
  });

  test('ten edits while offline are one upload', () async {
    cloud.online = false;
    for (var i = 1; i <= 10; i++) {
      await store.saveTrip(uid, _trip('t1', potholes: i));
    }
    cloud.online = true;
    await sync.push(uid);
    expect(cloud.puts, 1);
    expect((cloud.docs['$uid/trips/t1']?['hazards'] as Map)['pothole'], 10);
  });

  test('a deleted trip is deleted in the cloud too', () async {
    await store.saveTrip(uid, _trip('t1'));
    await sync.push(uid);
    await store.deleteTrip(uid, 't1');
    await sync.push(uid);
    expect(cloud.docs.containsKey('$uid/trips/t1'), isFalse);
  });

  test('no uploads while driving', () async {
    await store.saveTrip(uid, _trip('t1'));
    sync.driveActive = true;
    expect(await sync.push(uid), 0);
    sync.driveActive = false;
    expect(await sync.push(uid), 1);
  });

  test('reinstall: trips, driver details and saved hazards come back',
      () async {
    await store.saveTrip(uid, _trip('t1'));
    await store.saveTrip(uid, _trip('t2'));
    await store.saveDriverDetails(
        uid, const DriverDetails(plate: 'LEB-2322', vehicleModel: 'City'));
    await store.putSavedHazard('h1', {'id': 'h1', 'type': 'pothole'});
    await sync.push(uid);

    await _wipeLocal(store, uid); // app deleted and installed again
    expect(store.trips(uid), isEmpty);

    expect(await sync.restore(uid), 2);
    expect(store.trips(uid).map((t) => t.id).toSet(), {'t1', 't2'});
    expect(store.driverDetails(uid).plate, 'LEB-2322');
    expect(store.hasSavedHazard('h1'), isTrue);
    expect(store.pendingSyncCount(uid), 0,
        reason: 'restored data is not uploaded again');
  });

  test('restore never overwrites newer data on the phone', () async {
    await store.saveTrip(uid, _trip('t1', potholes: 1));
    await sync.push(uid);
    await store.saveTrip(uid, _trip('t1', potholes: 5)); // edited offline
    await sync.restore(uid);
    expect(store.trips(uid).single.hazards[HazardType.pothole], 5);
  });

  test('restore while offline keeps the phone data and fails quietly',
      () async {
    await store.saveTrip(uid, _trip('t1'));
    cloud.online = false;
    expect(await sync.restore(uid), 0);
    expect(store.trips(uid), hasLength(1));
  });

  test('account deletion removes the cloud copy and the queue', () async {
    await store.saveTrip(uid, _trip('t1'));
    await sync.push(uid);
    await store.saveTrip(uid, _trip('t2'));
    await sync.wipe(uid);
    expect(cloud.docs.keys.where((k) => k.startsWith('$uid/')), isEmpty);
    expect(store.pendingSyncCount(uid), 0);
  });

  test('trips saved before cloud backup existed are uploaded once', () async {
    await store.restoring(() => store.saveTrip(uid, _trip('old1')));
    expect(store.pendingSyncCount(uid), 0, reason: 'never queued');
    await sync.syncNow(uid);
    expect(cloud.docs.containsKey('$uid/trips/old1'), isTrue);
    expect(await store.queueExistingOnce(uid), 0, reason: 'only once');
  });

  test('another user on the same phone is kept apart', () async {
    await store.saveTrip(uid, _trip('t1'));
    await store.saveTrip('user-2', _trip('t9'));
    await sync.push(uid);
    expect(cloud.docs.keys, ['$uid/trips/t1']);
    expect(store.pendingSyncCount('user-2'), 1);
    await store.clearTrips('user-2');
    await store.clearSyncQueue('user-2');
  });
}
