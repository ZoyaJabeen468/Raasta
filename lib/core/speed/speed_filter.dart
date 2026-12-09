import 'dart:math' as math;

import 'speed_config.dart';

/// One GPS fix, as the filter needs it (no plugin types, so it is testable).
class SpeedFix {
  const SpeedFix({
    required this.at,
    required this.latitude,
    required this.longitude,
    this.speedKph,
    this.horizontalAccuracyM,
    this.speedAccuracyMps,
  });

  final DateTime at;
  final double latitude;
  final double longitude;

  /// Speed the phone reported, or null when it has none.
  final double? speedKph;

  /// Position uncertainty in metres, or null if unknown.
  final double? horizontalAccuracyM;

  /// Speed uncertainty in m/s, or null if unknown.
  final double? speedAccuracyMps;
}

/// Turns raw GPS fixes into a steady speed (M4, SRS OE-3 / CON-6).
///
/// - drops fixes with poor position accuracy
/// - uses the phone's speed when it is trustworthy, otherwise distance ÷
///   time between good fixes
/// - removes single spikes with a short median, then smooths with a
///   running average
/// - reports 0 below walking pace, where GPS drifts while parked
/// - says when the signal is stale ([isStale]) instead of keeping an old
///   speed (tunnels, underpasses)
class SpeedFilter {
  SpeedFilter(this.config);

  SpeedConfig config;

  final List<double> _recent = [];
  double _speedKph = 0;
  SpeedFix? _lastGood;
  DateTime? _lastGoodAt;

  /// Current filtered speed (km/h).
  double get speedKph => _speedKph;

  DateTime? get lastGoodAt => _lastGoodAt;

  /// No good fix for longer than [SpeedConfig.gpsStaleAfter].
  bool isStale(DateTime now) {
    final last = _lastGoodAt;
    return last == null || now.difference(last) > config.gpsStaleAfter;
  }

  /// Feeds one fix. Returns the new filtered speed, or null if the fix was
  /// rejected (the previous speed stays).
  double? add(SpeedFix fix) {
    final acc = fix.horizontalAccuracyM;
    if (acc != null && acc > config.maxHorizontalAccuracyM) return null;

    final raw = _rawSpeed(fix);
    _lastGood = fix;
    if (raw == null) return null;
    if (raw < 0 || raw > config.maxPlausibleKph) return null;
    _lastGoodAt = fix.at;

    _recent.add(raw);
    final window = config.medianWindow < 1 ? 1 : config.medianWindow;
    while (_recent.length > window) {
      _recent.removeAt(0);
    }
    final median = _median(_recent);

    final a = config.smoothing.clamp(0.0, 1.0);
    final smoothed =
        _recent.length == 1 ? median : a * median + (1 - a) * _speedKph;
    _speedKph = smoothed < config.stationaryBelowKph ? 0 : smoothed;
    return _speedKph;
  }

  /// Phone speed when trusted, else distance ÷ time from the last good fix.
  double? _rawSpeed(SpeedFix fix) {
    final reported = fix.speedKph;
    final speedAcc = fix.speedAccuracyMps;
    final trusted = reported != null &&
        reported >= 0 &&
        (speedAcc == null || speedAcc <= config.maxSpeedAccuracyMps);
    if (trusted) return reported;

    final prev = _lastGood;
    if (prev == null) return null;
    final dt = fix.at.difference(prev.at);
    if (dt < config.minDerivedInterval || dt > config.maxDerivedInterval) {
      return null;
    }
    final metres = distanceMeters(
      prev.latitude,
      prev.longitude,
      fix.latitude,
      fix.longitude,
    );
    return metres / (dt.inMilliseconds / 1000) * 3.6;
  }

  void reset() {
    _recent.clear();
    _speedKph = 0;
    _lastGood = null;
    _lastGoodAt = null;
  }

  static double _median(List<double> values) {
    final sorted = [...values]..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : (sorted[mid - 1] + sorted[mid]) / 2;
  }

  /// Great-circle distance in metres (haversine).
  static double distanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadiusM = 6371000.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLon = rad(lon2 - lon1);
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rad(lat1)) *
            math.cos(rad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return 2 * earthRadiusM * math.asin(math.sqrt(math.min(1.0, h)));
  }
}
