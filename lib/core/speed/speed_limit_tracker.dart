import 'speed_config.dart';

/// Where the active limit came from (shown on the HUD).
enum SpeedLimitSource {
  /// Settings → Road type (no sign limit in force).
  roadDefault,

  /// Read from a road sign by M3 (round disc, English or Urdu board).
  sign,
}

/// Holds the speed limit in force (M4 ↔ M3).
///
/// A limit read from a sign holds until a new sign, or until the driver has
/// gone [SpeedConfig.signLimitDistanceM] or [SpeedConfig.signLimitDuration]
/// without one; then it returns to the road-type default. This stops a
/// 40 km/h school-zone limit from following the driver onto a highway.
class SpeedLimitTracker {
  SpeedLimitTracker(SpeedConfig config)
    : _config = config,
      _limitKph = config.defaultLimitKph;

  SpeedConfig _config;
  int _limitKph;
  SpeedLimitSource _source = SpeedLimitSource.roadDefault;
  double _signAtOdometerM = 0;
  DateTime? _signAt;

  int get limitKph => _limitKph;
  SpeedLimitSource get source => _source;
  bool get fromSign => _source == SpeedLimitSource.sign;

  SpeedConfig get config => _config;

  /// New settings: a road-default limit follows the new road type at once;
  /// a sign limit stays until it expires.
  set config(SpeedConfig value) {
    _config = value;
    if (_source == SpeedLimitSource.roadDefault) {
      _limitKph = value.defaultLimitKph;
    }
  }

  /// A sign limit was read at [odometerM] metres into the trip.
  void setFromSign(
    int limitKph, {
    required double odometerM,
    required DateTime now,
  }) {
    _limitKph = limitKph;
    _source = SpeedLimitSource.sign;
    _signAtOdometerM = odometerM;
    _signAt = now;
  }

  /// Checks expiry. Returns true when a sign limit just expired and the
  /// limit went back to the road default.
  bool update({required double odometerM, required DateTime now}) {
    if (_source != SpeedLimitSource.sign) return false;
    final signAt = _signAt;
    final farEnough = odometerM - _signAtOdometerM >= _config.signLimitDistanceM;
    final longEnough =
        signAt != null && now.difference(signAt) >= _config.signLimitDuration;
    if (!farEnough && !longEnough) return false;
    _limitKph = _config.defaultLimitKph;
    _source = SpeedLimitSource.roadDefault;
    _signAt = null;
    return true;
  }

  /// Metres left before a sign limit expires by distance, or null.
  double? metresLeft(double odometerM) => _source == SpeedLimitSource.sign
      ? (_config.signLimitDistanceM - (odometerM - _signAtOdometerM))
            .clamp(0.0, _config.signLimitDistanceM)
      : null;

  void reset() {
    _limitKph = _config.defaultLimitKph;
    _source = SpeedLimitSource.roadDefault;
    _signAtOdometerM = 0;
    _signAt = null;
  }
}

/// Simulated speed for Settings → Speed demo (indoor viva/demo).
///
/// A 70-second loop relative to the limit: cruise under it, go over (first
/// warning), go far over (severe warning), slow back down (episode ends).
/// Small ±1 km/h wobble so the HUD looks alive.
double demoSpeedKph({
  required int second,
  required int limitKph,
  required SpeedConfig config,
}) {
  final t = second % 70;
  final double base;
  if (t < 15) {
    base = (limitKph - config.demoUnderKph).toDouble();
  } else if (t < 35) {
    base = (limitKph + config.demoOverKph).toDouble();
  } else if (t < 50) {
    base = (limitKph + config.demoSevereOverKph).toDouble();
  } else {
    base = (limitKph - config.demoUnderKph).toDouble();
  }
  final wobble = ((second * 7) % 3) - 1; // -1, 0, +1
  final speed = base + wobble;
  return speed < 0 ? 0 : speed;
}
