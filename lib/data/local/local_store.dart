import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/speed/speed_config.dart';
import '../models/app_settings.dart';
import '../models/driver_details.dart';
import '../models/language_preference.dart';
import '../models/trip_record.dart';
import '../models/user_profile.dart';

/// Local preferences, user cache, driver details and trip history.
class LocalStore {
  LocalStore._();
  static final LocalStore instance = LocalStore._();

  static const _usersBox = 'users';
  static const _tripsBox = 'trips';
  static const _driversBox = 'drivers';
  static const _hazardMapBox = 'hazard_map';
  static const _outboxBox = 'sync_outbox';

  static const _introSeenKey = 'intro_seen';
  static const _onboardingDoneKey = 'onboarding_done';
  static const _languageKey = 'language_preference';
  static const _darkModeKey = 'dark_mode';
  static const _voiceAlertsKey = 'voice_alerts';
  static const _hazardAlertsKey = 'hazard_alerts';
  static const _wrongWayDemoKey = 'wrong_way_demo';
  static const _wrongWayVideoTestKey = 'wrong_way_video_test';
  static const _signDetectionKey = 'sign_detection';
  static const _speedAlertsKey = 'speed_alerts';
  static const _roadTypeKey = 'speed_road_type';
  static const _customLimitKey = 'speed_custom_limit_kph';
  static const _toleranceKey = 'speed_tolerance_kph';
  static const _speedDemoKey = 'speed_demo';

  bool _ready = false;

  Future<void> init() async {
    if (_ready) return;
    await Hive.initFlutter();
    await Hive.openBox(_usersBox);
    await Hive.openBox(_tripsBox);
    await Hive.openBox(_driversBox);
    await Hive.openBox(_hazardMapBox);
    await Hive.openBox(_outboxBox);
    _ready = true;
  }

  /// Tests: a plain Hive folder instead of the Flutter app directory.
  @visibleForTesting
  Future<void> initAt(String dir) async {
    Hive.init(dir);
    for (final b in [
      _usersBox,
      _tripsBox,
      _driversBox,
      _hazardMapBox,
      _outboxBox,
    ]) {
      await Hive.openBox(b);
    }
    _ready = true;
  }

  void _ensure() {
    if (!_ready) {
      throw StateError('LocalStore.init() must be called before use');
    }
  }

  Box<dynamic> _box(String name) {
    _ensure();
    return Hive.box(name);
  }

  // ------------------------------------------------------ cloud backup queue

  /// Signed-in user, for changes that are not keyed by user (GPS hazards).
  /// Set by AuthProvider; null when signed out.
  String? syncUserId;

  /// Cloud restore writes: saved locally without queueing an upload again.
  bool _restoring = false;

  /// Remembers that `users/{uid}/{collection}/{id}` must be uploaded (or
  /// deleted) the next time the phone is online. One entry per document,
  /// so ten edits while offline are one upload.
  Future<void> _queue(
    String uid,
    String collection,
    String id, {
    bool delete = false,
  }) async {
    if (_restoring || uid.isEmpty) return;
    await _box(_outboxBox).put(SyncOp.keyFor(uid, collection, id), {
      'op': delete ? 'delete' : 'put',
      'at': DateTime.now().toIso8601String(),
    });
  }

  /// Uploads waiting for [uid], oldest first.
  List<SyncOp> pendingSync(String uid) {
    final box = _box(_outboxBox);
    final out = <SyncOp>[];
    for (final key in box.keys) {
      if (key is! String) continue;
      final op = SyncOp.parse(key, box.get(key));
      if (op != null && op.uid == uid) out.add(op);
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  int pendingSyncCount(String uid) => pendingSync(uid).length;

  /// Data saved before cloud backup existed was never queued: queue all of
  /// it once per user. Returns how many documents were queued.
  Future<int> queueExistingOnce(String uid) async {
    final flag = '__backfill|$uid';
    final outbox = _box(_outboxBox);
    if (outbox.get(flag) == true) return 0;
    var n = 0;
    for (final t in trips(uid)) {
      await _queue(uid, SyncOp.trips, t.id);
      n++;
    }
    if (hasDriverDetails(uid)) {
      await _queue(uid, SyncOp.meta, SyncOp.driverDoc);
      n++;
    }
    if (_box(_usersBox).get(uid) is Map) {
      await _queue(uid, SyncOp.meta, SyncOp.profileDoc);
      n++;
    }
    for (final key in _box(_hazardMapBox).keys) {
      await _queue(uid, SyncOp.hazards, key.toString());
      n++;
    }
    await outbox.put(flag, true);
    return n;
  }

  /// Drops [op] if it was not queued again while it uploaded.
  Future<void> markSynced(SyncOp op) async {
    final box = _box(_outboxBox);
    final now = SyncOp.parse(op.key, box.get(op.key));
    if (now != null && now.at == op.at) await box.delete(op.key);
  }

  Future<void> clearSyncQueue(String uid) async {
    final box = _box(_outboxBox);
    await box.deleteAll(
      box.keys.whereType<String>().where((k) => k.startsWith('$uid|')).toList(),
    );
    await box.delete('__backfill|$uid');
  }

  /// Current local copy of a queued document, or null when it was deleted.
  Map<String, dynamic>? localDocument(SyncOp op) {
    Object? value;
    switch (op.collection) {
      case SyncOp.trips:
        value = _box(_tripsBox).get(_tripKey(op.uid, op.id));
      case SyncOp.hazards:
        value = _box(_hazardMapBox).get(op.id);
      case SyncOp.meta when op.id == SyncOp.driverDoc:
        value = _box(_driversBox).get(op.uid);
      case SyncOp.meta when op.id == SyncOp.profileDoc:
        value = _box(_usersBox).get(op.uid);
    }
    if (value is! Map) return null;
    return {for (final e in value.entries) e.key.toString(): e.value};
  }

  /// Writes cloud data back to the phone without queueing it again.
  Future<T> restoring<T>(Future<T> Function() action) async {
    _restoring = true;
    try {
      return await action();
    } finally {
      _restoring = false;
    }
  }

  bool hasTrip(String userId, String tripId) =>
      _box(_tripsBox).containsKey(_tripKey(userId, tripId));

  bool hasSavedHazard(String id) => _box(_hazardMapBox).containsKey(id);

  bool hasDriverDetails(String userId) => _box(_driversBox).get(userId) is Map;

  // ---------------------------------------------------------------- users

  Future<void> saveUser(UserProfile user) async {
    await _box(_usersBox).put(user.id, user.toMap());
    await _queue(user.id, SyncOp.meta, SyncOp.profileDoc);
  }

  UserProfile? findById(String id) {
    final value = _box(_usersBox).get(id);
    if (value == null) return null;
    return UserProfile.fromMap(Map<dynamic, dynamic>.from(value as Map));
  }

  // ---------------------------------------------------------------- trips

  String _tripKey(String userId, String tripId) => '$userId|$tripId';

  Future<void> saveTrip(String userId, TripRecord trip) async {
    await _box(_tripsBox).put(_tripKey(userId, trip.id), trip.toMap());
    await _queue(userId, SyncOp.trips, trip.id);
  }

  List<TripRecord> trips(String userId) {
    final box = _box(_tripsBox);
    final prefix = '$userId|';
    final result = <TripRecord>[];
    for (final key in box.keys) {
      if (key is! String || !key.startsWith(prefix)) continue;
      final value = box.get(key);
      if (value is Map) {
        result.add(TripRecord.fromMap(Map<dynamic, dynamic>.from(value)));
      }
    }
    result.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return result;
  }

  Future<void> deleteTrip(String userId, String tripId) async {
    await _box(_tripsBox).delete(_tripKey(userId, tripId));
    await _queue(userId, SyncOp.trips, tripId, delete: true);
  }

  Future<void> clearTrips(String userId) async {
    final box = _box(_tripsBox);
    final prefix = '$userId|';
    final keys = box.keys
        .whereType<String>()
        .where((k) => k.startsWith(prefix))
        .toList();
    await box.deleteAll(keys);
    for (final k in keys) {
      await _queue(
        userId,
        SyncOp.trips,
        k.substring(prefix.length),
        delete: true,
      );
    }
  }

  // ----------------------------------------------------- GPS hazard memory

  /// Road hazards saved with their location (shared by everyone who drives
  /// with this phone: they describe the road, not the driver).
  List<Map<dynamic, dynamic>> savedHazards() => [
    for (final v in _box(_hazardMapBox).values)
      if (v is Map) Map<dynamic, dynamic>.from(v),
  ];

  Future<void> putSavedHazard(String id, Map<String, dynamic> value) async {
    await _box(_hazardMapBox).put(id, value);
    final uid = syncUserId;
    if (uid != null) await _queue(uid, SyncOp.hazards, id);
  }

  Future<void> deleteSavedHazard(String id) async {
    await _box(_hazardMapBox).delete(id);
    final uid = syncUserId;
    if (uid != null) await _queue(uid, SyncOp.hazards, id, delete: true);
  }

  // -------------------------------------------------------- driver details

  DriverDetails driverDetails(String userId) {
    final value = _box(_driversBox).get(userId);
    if (value is! Map) return DriverDetails.empty;
    return DriverDetails.fromMap(Map<dynamic, dynamic>.from(value));
  }

  Future<void> saveDriverDetails(String userId, DriverDetails details) async {
    await _box(_driversBox).put(userId, details.toMap());
    await _queue(userId, SyncOp.meta, SyncOp.driverDoc);
  }

  Future<void> clearDriverDetails(String userId) async {
    await _box(_driversBox).delete(userId);
    await _queue(userId, SyncOp.meta, SyncOp.driverDoc, delete: true);
  }

  // ------------------------------------------------------------- app flags

  Future<bool> hasSeenIntro() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_introSeenKey) ?? false;
  }

  Future<void> markIntroSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_introSeenKey, true);
  }

  Future<bool> isOnboardingDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_onboardingDoneKey) ?? false;
  }

  Future<void> markOnboardingDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingDoneKey, true);
  }

  Future<LanguagePreference> language() async {
    final prefs = await SharedPreferences.getInstance();
    return LanguagePreference.fromStorage(prefs.getString(_languageKey));
  }

  Future<void> setLanguage(LanguagePreference language) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languageKey, language.name);
  }

  // -------------------------------------------------------------- settings

  Future<AppSettings> settings() async {
    final prefs = await SharedPreferences.getInstance();
    return AppSettings(
      darkMode: prefs.getBool(_darkModeKey) ?? false,
      voiceAlerts: prefs.getBool(_voiceAlertsKey) ?? true,
      hazardAlerts: prefs.getBool(_hazardAlertsKey) ?? true,
      language: LanguagePreference.fromStorage(prefs.getString(_languageKey)),
      wrongWayDemoMode: prefs.getBool(_wrongWayDemoKey) ?? false,
      wrongWayVideoTest: prefs.getBool(_wrongWayVideoTestKey) ?? false,
      signDetection:
          prefs.getBool(_signDetectionKey) ??
          AppSettings.defaults.signDetection,
      speedAlerts:
          prefs.getBool(_speedAlertsKey) ?? AppSettings.defaults.speedAlerts,
      roadType: RoadType.fromName(prefs.getString(_roadTypeKey)),
      customSpeedLimitKph:
          prefs.getInt(_customLimitKey) ??
          AppSettings.defaults.customSpeedLimitKph,
      speedToleranceKph:
          prefs.getInt(_toleranceKey) ?? AppSettings.defaults.speedToleranceKph,
      speedDemoMode:
          prefs.getBool(_speedDemoKey) ?? AppSettings.defaults.speedDemoMode,
    );
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_darkModeKey, settings.darkMode);
    await prefs.setBool(_voiceAlertsKey, settings.voiceAlerts);
    await prefs.setBool(_hazardAlertsKey, settings.hazardAlerts);
    await prefs.setString(_languageKey, settings.language.name);
    await prefs.setBool(_wrongWayDemoKey, settings.wrongWayDemoMode);
    await prefs.setBool(_speedAlertsKey, settings.speedAlerts);
    await prefs.setString(_roadTypeKey, settings.roadType.name);
    await prefs.setInt(_customLimitKey, settings.customSpeedLimitKph);
    await prefs.setInt(_toleranceKey, settings.speedToleranceKph);
    await prefs.setBool(_speedDemoKey, settings.speedDemoMode);
    await prefs.setBool(_wrongWayVideoTestKey, settings.wrongWayVideoTest);
    await prefs.setBool(_signDetectionKey, settings.signDetection);
  }
}

/// One waiting cloud upload: put or delete `users/{uid}/{collection}/{id}`.
class SyncOp {
  const SyncOp({
    required this.uid,
    required this.collection,
    required this.id,
    required this.delete,
    required this.at,
  });

  static const trips = 'trips';
  static const hazards = 'hazards';
  static const meta = 'meta';
  static const driverDoc = 'driver';
  static const profileDoc = 'profile';

  final String uid;
  final String collection;
  final String id;
  final bool delete;
  final String at;

  String get key => keyFor(uid, collection, id);

  static String keyFor(String uid, String collection, String id) =>
      '$uid|$collection|$id';

  static SyncOp? parse(String key, Object? value) {
    final parts = key.split('|');
    if (parts.length < 3 || value is! Map) return null;
    return SyncOp(
      uid: parts[0],
      collection: parts[1],
      id: parts.sublist(2).join('|'),
      delete: value['op'] == 'delete',
      at: value['at'] as String? ?? '',
    );
  }
}
