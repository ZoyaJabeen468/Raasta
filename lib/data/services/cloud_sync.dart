import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../core/config/firebase_bootstrap.dart';
import '../local/local_store.dart';
import '../models/driver_details.dart';
import '../models/trip_record.dart';

/// Where backups live: `users/{uid}/{collection}/{id}`.
abstract class CloudBackend {
  Future<void> put(
      String uid, String collection, String id, Map<String, dynamic> data);
  Future<void> delete(String uid, String collection, String id);

  /// Every document of one collection, by id.
  Future<Map<String, Map<String, dynamic>>> all(String uid, String collection);

  /// Removes everything stored for [uid] (account deletion).
  Future<void> wipe(String uid);
}

class FirestoreBackend implements CloudBackend {
  FirestoreBackend([FirebaseFirestore? db]) : _db = db;
  FirebaseFirestore? _db;

  FirebaseFirestore get db => _db ??= FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _col(String uid, String c) =>
      db.collection('users').doc(uid).collection(c);

  @override
  Future<void> put(
          String uid, String collection, String id, Map<String, dynamic> data) =>
      _col(uid, collection).doc(id).set(data);

  @override
  Future<void> delete(String uid, String collection, String id) =>
      _col(uid, collection).doc(id).delete();

  @override
  Future<Map<String, Map<String, dynamic>>> all(
      String uid, String collection) async {
    // From the server: the local cache could be empty after a reinstall.
    final snap =
        await _col(uid, collection).get(const GetOptions(source: Source.server));
    return {for (final d in snap.docs) d.id: d.data()};
  }

  @override
  Future<void> wipe(String uid) async {
    for (final c in CloudSync.collections) {
      final snap = await _col(uid, c).get(const GetOptions(source: Source.server));
      // Firestore batches hold at most 500 writes.
      for (var i = 0; i < snap.docs.length; i += 400) {
        final batch = db.batch();
        for (final d in snap.docs.skip(i).take(400)) {
          batch.delete(d.reference);
        }
        await batch.commit();
      }
    }
  }
}

/// Offline-first cloud backup of the driver's own data (text only: trips,
/// driver details, profile, GPS hazard memory; never camera frames).
///
/// Everything is saved on the phone first ([LocalStore] queues an upload
/// for each change). [push] sends the queue when the phone is online and no
/// drive is running; anything that fails stays queued for the next try.
/// [restore] brings the cloud copy back after a reinstall or on a new phone.
class CloudSync {
  CloudSync({LocalStore? store, CloudBackend? backend, bool? enabled})
      : _store = store ?? LocalStore.instance,
        _backend = backend ?? FirestoreBackend(),
        _enabledOverride = enabled;

  static final CloudSync instance = CloudSync();

  static const collections = [SyncOp.trips, SyncOp.meta, SyncOp.hazards];

  /// One request; a phone with no signal fails this fast and keeps the queue.
  static const requestTimeout = Duration(seconds: 15);
  static const pushEvery = Duration(minutes: 5);

  final LocalStore _store;
  final CloudBackend _backend;
  final bool? _enabledOverride;

  bool get enabled => _enabledOverride ?? FirebaseBootstrap.ready;

  /// No uploads while driving: the camera and GPS get the phone.
  bool driveActive = false;

  bool _pushing = false;
  Timer? _timer;
  DateTime? lastSyncedAt;
  String? lastError;

  /// Starts the background retry for [uid] (null stops it).
  void start(String? uid) {
    _timer?.cancel();
    _timer = null;
    _store.syncUserId = uid;
    if (uid == null || !enabled) return;
    _timer = Timer.periodic(pushEvery, (_) => unawaited(push(uid)));
  }

  /// Sends queued changes. Returns how many were uploaded.
  Future<int> push(String uid) async {
    if (!enabled || driveActive || _pushing) return 0;
    _pushing = true;
    var sent = 0;
    try {
      for (final op in _store.pendingSync(uid)) {
        final doc = op.delete ? null : _store.localDocument(op);
        if (doc == null) {
          await _backend
              .delete(uid, op.collection, op.id)
              .timeout(requestTimeout);
        } else {
          await _backend
              .put(uid, op.collection, op.id, doc)
              .timeout(requestTimeout);
        }
        await _store.markSynced(op);
        sent++;
      }
      lastSyncedAt = DateTime.now();
      lastError = null;
    } catch (e) {
      // Offline or slow: the rest stays queued for the next try.
      lastError = e.toString();
      debugPrint('RAASTA cloud: push stopped after $sent ($e)');
    } finally {
      _pushing = false;
    }
    return sent;
  }

  /// Copies cloud data the phone does not have (reinstall, new phone).
  /// Local data always wins: nothing on the phone is overwritten. Returns
  /// how many trips were added.
  Future<int> restore(String uid) async {
    if (!enabled) return 0;
    try {
      final trips =
          await _backend.all(uid, SyncOp.trips).timeout(requestTimeout);
      final meta = await _backend.all(uid, SyncOp.meta).timeout(requestTimeout);
      final hazards =
          await _backend.all(uid, SyncOp.hazards).timeout(requestTimeout);
      final pendingDeletes = {
        for (final op in _store.pendingSync(uid))
          if (op.delete) op.key,
      };
      var added = 0;
      await _store.restoring(() async {
        for (final e in trips.entries) {
          if (_store.hasTrip(uid, e.key)) continue;
          if (pendingDeletes
              .contains(SyncOp.keyFor(uid, SyncOp.trips, e.key))) {
            continue;
          }
          await _store.saveTrip(uid, TripRecord.fromMap(e.value));
          added++;
        }
        final driver = meta[SyncOp.driverDoc];
        if (driver != null && !_store.hasDriverDetails(uid)) {
          await _store.saveDriverDetails(uid, DriverDetails.fromMap(driver));
        }
        for (final e in hazards.entries) {
          if (_store.hasSavedHazard(e.key)) continue;
          await _store.putSavedHazard(e.key, e.value);
        }
      });
      lastError = null;
      return added;
    } catch (e) {
      lastError = e.toString();
      debugPrint('RAASTA cloud: restore skipped ($e)');
      return 0;
    }
  }

  /// After sign-in: bring back cloud data, then upload what is waiting.
  Future<int> syncNow(String uid) async {
    final added = await restore(uid);
    // Trips from before cloud backup existed (only after restore, so a
    // fresh install does not re-upload what it just downloaded).
    if (enabled) await _store.queueExistingOnce(uid);
    await push(uid);
    return added;
  }

  /// Account deletion: removes the cloud copy and the waiting queue.
  Future<void> wipe(String uid) async {
    _timer?.cancel();
    if (enabled) {
      await _backend.wipe(uid).timeout(const Duration(seconds: 30));
    }
    await _store.clearSyncQueue(uid);
  }
}
