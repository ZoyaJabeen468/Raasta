import 'dart:math' as math;

import '../local/local_store.dart';
import '../models/hazard_type.dart';
import '../models/saved_hazard.dart';

/// Where saved hazards are kept. The app uses [LocalStore]; tests use memory.
abstract class HazardMapStore {
  List<Map<dynamic, dynamic>> loadAll();
  Future<void> put(String id, Map<String, dynamic> value);
  Future<void> delete(String id);
}

/// Saved hazards in the phone's local Hive storage.
class LocalHazardMapStore implements HazardMapStore {
  LocalHazardMapStore([LocalStore? store])
      : _store = store ?? LocalStore.instance;
  final LocalStore _store;

  @override
  List<Map<dynamic, dynamic>> loadAll() => _store.savedHazards();

  @override
  Future<void> put(String id, Map<String, dynamic> value) =>
      _store.putSavedHazard(id, value);

  @override
  Future<void> delete(String id) => _store.deleteSavedHazard(id);
}

/// A saved hazard that is ahead of the car, with how far.
class HazardAhead {
  const HazardAhead(this.hazard, this.distanceMeters);
  final SavedHazard hazard;
  final double distanceMeters;
}

/// GPS hazard memory: road hazards the camera confirmed are saved with their
/// location and direction of travel. On later drives the app warns before
/// reaching them, because the camera alone only sees road damage ~10–15 m
/// ahead at ~1 fps (video test, 2026-12-01).
///
/// Self-cleaning, so a repaired pothole does not warn forever:
/// - passing a saved hazard with the camera on and not seeing it again counts
///   a miss; [missesToForget] misses in a row remove it;
/// - anything not seen for [forgetAfter] is removed.
class HazardMap {
  HazardMap(this._store);

  final HazardMapStore _store;
  final List<SavedHazard> _items = [];
  bool _loaded = false;

  /// Only these are remembered (fixed to the road). Cracks are left out:
  /// they are the noisiest class and would mean many "Cracked road" warnings.
  static const savedTypes = {
    HazardType.pothole,
    HazardType.speedBump,
  };

  /// Weak boxes do not create a new saved hazard, so false ones do not pile
  /// up.
  static const minSaveConfidence = 0.50;

  /// A re-sighting of a saved hazard counts from the live alert gate, so a
  /// real pothole seen at 0.45 is not wrongly counted as repaired.
  static const minConfirmConfidence = 0.42;

  /// The same type this close is the same hazard (GPS is ~5–10 m off).
  static const mergeMeters = 15.0;

  /// How far ahead of the car the camera sees road damage.
  static const cameraLeadMeters = 10.0;

  /// Warn when a saved hazard is this far ahead.
  static const warnMinMeters = 30.0;
  static const warnMaxMeters = 200.0;

  /// Lead time: at speed, warn about this many seconds ahead (capped by
  /// [warnMaxMeters]).
  static const warnLeadSeconds = 12.0;

  /// "Ahead" = at most this far to the side of the line of travel. A 25°
  /// cone was ~90 m wide at 200 m and caught parallel / service roads.
  static const maxSideMeters = 15.0;

  /// Saved while driving the same way = heading within this angle.
  static const sameDirectionDegrees = 60.0;

  /// A pass counts once the hazard is this close or behind the car.
  static const passMeters = 12.0;

  /// Passes in a row with the camera on and no sighting before a hazard is
  /// treated as repaired. 3, not 2: the model finds a pothole only ~40% of
  /// frames, so two misses happen on real potholes too.
  static const missesToForget = 3;
  static const forgetAfter = Duration(days: 60);

  /// Upper bound so the list never grows large (~100 bytes each).
  static const maxSaved = 5000;

  /// Ids already announced this trip (each speaks once per trip).
  final Set<String> _announced = {};

  /// Ids being approached with the camera on: id -> when the approach began.
  final Map<String, DateTime> _approaching = {};

  /// Ids whose pass was already judged this trip (one verdict per trip).
  final Set<String> _passed = {};

  int get length => _items.length;
  List<SavedHazard> get items => List.unmodifiable(_items);

  /// Reads saved hazards and drops expired ones. Safe to call again.
  Future<void> load(DateTime now) async {
    if (_loaded) return;
    _loaded = true;
    for (final raw in _store.loadAll()) {
      final h = SavedHazard.fromMap(raw);
      if (h == null) continue;
      if (now.difference(h.lastSeen) > forgetAfter) {
        await _store.delete(h.id);
        continue;
      }
      _items.add(h);
    }
  }

  /// New trip: every saved hazard may warn once again.
  void startTrip() {
    _announced.clear();
    _approaching.clear();
    _passed.clear();
  }

  /// The camera confirmed a road hazard at the car's position.
  /// Returns the saved (new or merged) hazard, or null if not saved.
  Future<SavedHazard?> record({
    required HazardType type,
    required double confidence,
    required double latitude,
    required double longitude,
    required double? headingDegrees,
    required DateTime at,
  }) async {
    if (!savedTypes.contains(type) || confidence < minConfirmConfidence) {
      return null;
    }
    // Without a direction a saved hazard would warn both ways (e.g. from the
    // other side of a divided road), so it is not saved.
    if (headingDegrees == null) return null;
    // The camera sees road damage ~10 m ahead of the car, so save the spot
    // ahead along the direction of travel, not where the car was.
    final p = offsetPoint(latitude, longitude, headingDegrees, cameraLeadMeters);
    latitude = p.lat;
    longitude = p.lng;
    SavedHazard? match;
    var best = double.infinity;
    for (final h in _items) {
      if (h.type != type) continue;
      if (!_sameDirection(h.headingDegrees, headingDegrees)) continue;
      final d = distanceMeters(latitude, longitude, h.latitude, h.longitude);
      if (d <= mergeMeters && d < best) {
        best = d;
        match = h;
      }
    }
    if (match != null) {
      match
        ..lastSeen = at
        ..seenCount += 1
        ..missCount = 0;
      // Seen this trip: do not warn about it again now.
      _announced.add(match.id);
      await _store.put(match.id, match.toMap());
      return match;
    }
    if (confidence < minSaveConfidence) return null;
    final h = SavedHazard(
      id: '${type.name}_${at.microsecondsSinceEpoch}',
      type: type,
      latitude: latitude,
      longitude: longitude,
      headingDegrees: headingDegrees,
      firstSeen: at,
      lastSeen: at,
    );
    _items.add(h);
    _announced.add(h.id);
    await _store.put(h.id, h.toMap());
    if (_items.length > maxSaved) {
      _items.sort((a, b) => a.lastSeen.compareTo(b.lastSeen));
      final oldest = _items.removeAt(0);
      await _store.delete(oldest.id);
    }
    return h;
  }

  /// The nearest saved hazard ahead that has not been announced this trip,
  /// or null. Marks it announced.
  HazardAhead? nextWarning({
    required double latitude,
    required double longitude,
    required double? headingDegrees,
    required double speedKph,
  }) {
    if (headingDegrees == null || speedKph < 5) return null;
    final reach = math.min(
      warnMaxMeters,
      math.max(warnMinMeters * 2, speedKph / 3.6 * warnLeadSeconds),
    );
    HazardAhead? best;
    for (final h in _items) {
      if (_announced.contains(h.id)) continue;
      final a = _ahead(h, latitude, longitude, headingDegrees);
      if (a == null || a < warnMinMeters || a > reach) continue;
      if (best == null || a < best.distanceMeters) best = HazardAhead(h, a);
    }
    if (best != null) _announced.add(best.hazard.id);
    return best;
  }

  /// Tracks passes so repaired hazards are forgotten. Call on every GPS
  /// sample. [cameraOn] = the live model is running, so a miss is meaningful.
  Future<void> updatePasses({
    required double latitude,
    required double longitude,
    required double? headingDegrees,
    required bool cameraOn,
    required DateTime now,
  }) async {
    if (headingDegrees == null) return;
    // Start watching hazards coming up within camera range.
    if (cameraOn) {
      for (final h in _items) {
        if (_approaching.containsKey(h.id) || _passed.contains(h.id)) continue;
        final a = _ahead(h, latitude, longitude, headingDegrees);
        if (a != null && a <= warnMinMeters + 20) _approaching[h.id] = now;
      }
    }
    // Finish passes: the hazard is now beside / behind the car.
    final done = <String>[];
    for (final entry in _approaching.entries) {
      final h = _byId(entry.key);
      if (h == null) {
        done.add(entry.key);
        continue;
      }
      final r = _relative(h, latitude, longitude, headingDegrees);
      final passed = (r.along < 0 && r.distance <= 60) || r.distance <= passMeters;
      final gaveUp = now.difference(entry.value) > const Duration(seconds: 40);
      if (!passed && !gaveUp) continue;
      done.add(entry.key);
      _passed.add(entry.key);
      if (gaveUp && !passed) continue; // turned off the road: no verdict
      if (!h.lastSeen.isBefore(entry.value)) continue; // seen again: fine
      h.missCount += 1;
      if (h.missCount >= missesToForget) {
        _items.remove(h);
        await _store.delete(h.id);
      } else {
        await _store.put(h.id, h.toMap());
      }
    }
    for (final id in done) {
      _approaching.remove(id);
    }
  }

  SavedHazard? _byId(String id) {
    for (final h in _items) {
      if (h.id == id) return h;
    }
    return null;
  }

  /// Metres ahead along the line of travel, or null if it is behind, too far
  /// to the side (another road), or was saved driving the other way.
  double? _ahead(
    SavedHazard h,
    double latitude,
    double longitude,
    double headingDegrees,
  ) {
    if (!_sameDirection(h.headingDegrees, headingDegrees)) return null;
    final r = _relative(h, latitude, longitude, headingDegrees);
    if (r.along <= 0 || r.side.abs() > maxSideMeters) return null;
    return r.along;
  }

  /// Hazard position relative to the car: [along] the line of travel
  /// (negative = behind), [side] across it, and straight-line [distance].
  ({double along, double side, double distance}) _relative(
    SavedHazard h,
    double latitude,
    double longitude,
    double headingDegrees,
  ) {
    final d = distanceMeters(latitude, longitude, h.latitude, h.longitude);
    final b = bearingDegrees(latitude, longitude, h.latitude, h.longitude);
    final a = (b - headingDegrees) * math.pi / 180;
    return (along: d * math.cos(a), side: d * math.sin(a), distance: d);
  }

  static bool _sameDirection(double? a, double? b) {
    if (a == null || b == null) return true;
    return angleBetween(a, b) <= sameDirectionDegrees;
  }

  /// Great-circle distance in metres.
  static double distanceMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const r = 6371000.0;
    final p1 = _rad(lat1);
    final p2 = _rad(lat2);
    final dp = _rad(lat2 - lat1);
    final dl = _rad(lng2 - lng1);
    final a = math.sin(dp / 2) * math.sin(dp / 2) +
        math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  /// Compass bearing from point 1 to point 2, 0–360.
  static double bearingDegrees(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final p1 = _rad(lat1);
    final p2 = _rad(lat2);
    final dl = _rad(lng2 - lng1);
    final y = math.sin(dl) * math.cos(p2);
    final x = math.cos(p1) * math.sin(p2) -
        math.sin(p1) * math.cos(p2) * math.cos(dl);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  /// Point [meters] from (lat, lng) along compass [bearing].
  static ({double lat, double lng}) offsetPoint(
    double lat,
    double lng,
    double bearing,
    double meters,
  ) {
    const r = 6371000.0;
    final d = meters / r;
    final b = _rad(bearing);
    final p1 = _rad(lat);
    final l1 = _rad(lng);
    final p2 = math.asin(
      math.sin(p1) * math.cos(d) + math.cos(p1) * math.sin(d) * math.cos(b),
    );
    final l2 = l1 +
        math.atan2(
          math.sin(b) * math.sin(d) * math.cos(p1),
          math.cos(d) - math.sin(p1) * math.sin(p2),
        );
    return (lat: p2 * 180 / math.pi, lng: l2 * 180 / math.pi);
  }

  /// Smallest angle between two compass headings, 0–180.
  static double angleBetween(double a, double b) {
    final d = (a - b).abs() % 360;
    return d > 180 ? 360 - d : d;
  }

  static double _rad(double deg) => deg * math.pi / 180;
}
