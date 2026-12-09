import 'traffic_flow_estimator.dart';

/// What the drive session should do after one [WrongWayService.tick].
class WrongWayUpdate {
  const WrongWayUpdate({
    this.confirmed = false,
    this.repeatVoice = false,
    this.cleared = false,
    this.turned = false,
  });

  static const none = WrongWayUpdate();

  /// Wrong-way just confirmed: log one event, show the warning, speak.
  final bool confirmed;

  /// Still wrong-way: speak the warning again.
  final bool repeatVoice;

  /// The warning is over (back with the flow, or evidence went quiet).
  final bool cleared;

  /// A turn was detected: the caller should forget old flow evidence.
  final bool turned;
}

/// M6 wrong-way decision: camera traffic flow, confirmed over time.
///
/// * FE-2 / FE-3: [TrafficFlowEstimator] says whether vehicles in our path
///   face us while GPS says we are moving forward.
/// * FE-4: the conflict must add up to [confirmFor] (60 s). Gaps with no
///   vehicles pause the timer; seeing traffic going our way resets it; a turn
///   (heading change above [turnDegrees]) resets it, so U-turns, junctions
///   and lane changes do not raise alarms.
/// * FE-5: once confirmed the warning stays active, repeats by voice every
///   [voiceRepeatEvery] (at most [maxVoiceRepeats] times) and clears when the
///   flow is with us again or the evidence has been quiet for [clearAfterQuiet].
///
/// **Demo mode** ([demoForceConflict]) treats every tick as conflict so the
/// flow can be shown indoors, confirming after [demoConfirmFor].
class WrongWayService {
  static const confirmFor = Duration(seconds: 60);
  static const demoConfirmFor = Duration(seconds: 20);

  /// Minimum gap between two separately confirmed wrong-way events.
  static const cooldown = Duration(seconds: 90);

  /// Below this the car is not really driving, so time does not count.
  static const minSpeedKph = 8.0;

  /// Longer than this without facing-us vehicles resets the timer.
  static const maxEvidenceGap = Duration(seconds: 15);

  /// A heading change this large within [turnWindow] counts as a turn.
  static const turnDegrees = 45.0;
  static const turnWindow = Duration(seconds: 6);

  static const voiceRepeatEvery = Duration(seconds: 20);
  static const maxVoiceRepeats = 3;

  /// An active warning ends after this long with no facing-us vehicles.
  static const clearAfterQuiet = Duration(seconds: 30);

  /// Max headingAccuracy (degrees) accepted from Geolocator.
  static const maxHeadingAccuracyDeg = 45.0;

  /// Ticks further apart than this (app paused, slow phone) add only this.
  static const _maxStep = Duration(seconds: 2);

  bool demoForceConflict = false;

  Duration _accumulated = Duration.zero;
  DateTime? _lastTick;
  DateTime? _lastAgainstAt;
  DateTime? _lastConfirmedAt;
  DateTime? _lastVoiceAt;
  int _repeats = 0;
  bool _active = false;
  bool _acknowledged = false;
  final List<({DateTime at, double heading})> _headings = [];

  /// A confirmed warning is on screen.
  bool get isActive => _active;

  /// The driver tapped the warning; no more voice repeats this time.
  bool get isAcknowledged => _acknowledged;

  Duration get _confirmDuration =>
      demoForceConflict ? demoConfirmFor : confirmFor;

  /// Whole seconds of confirmed conflict so far, or null when none.
  int? conflictElapsedSeconds(DateTime now) {
    if (_active || _accumulated <= Duration.zero) return null;
    return _accumulated.inSeconds;
  }

  /// Seconds until a warning can fire if the conflict continues, or null when
  /// no conflict is building. Includes any remaining [cooldown], so the HUD
  /// never sits at "0 s" while a warning is held back.
  int? secondsUntilAlert(DateTime now) {
    if (_active || _accumulated <= Duration.zero) return null;
    var left = _confirmDuration - _accumulated;
    final lastConfirmed = _lastConfirmedAt;
    if (lastConfirmed != null) {
      final cooling = cooldown - now.difference(lastConfirmed);
      if (cooling > left) left = cooling;
    }
    if (left.isNegative) return 0;
    // Round up so the chip reads 1 s, not 0 s, in the last second.
    return (left.inMilliseconds / 1000).ceil();
  }

  void reset() {
    _accumulated = Duration.zero;
    _lastTick = null;
    _lastAgainstAt = null;
    _lastConfirmedAt = null;
    _lastVoiceAt = null;
    _repeats = 0;
    _active = false;
    _acknowledged = false;
    _headings.clear();
  }

  /// The driver dismissed the warning. Voice stops; in demo mode the warning
  /// also ends so the demo can be run again after [cooldown].
  void acknowledge() {
    if (!_active) return;
    _acknowledged = true;
    if (demoForceConflict) {
      _active = false;
      _accumulated = Duration.zero;
    }
  }

  /// Call once per second while the trip is running.
  ///
  /// [speedReliable] is false when speed is simulated (no GPS): real mode
  /// then never counts time, because we cannot know the car is moving.
  WrongWayUpdate tick({
    required DateTime now,
    required double speedKph,
    required bool speedReliable,
    required TrafficFlow flow,
    double? headingDegrees,
    bool headingAccurate = false,
  }) {
    final last = _lastTick;
    _lastTick = now;
    var step = last == null ? Duration.zero : now.difference(last);
    if (step.isNegative) step = Duration.zero;
    if (step > _maxStep) step = _maxStep;

    final moving = speedReliable && speedKph >= minSpeedKph;

    if (!demoForceConflict &&
        moving &&
        _turnDetected(now, headingDegrees, headingAccurate)) {
      _accumulated = Duration.zero;
      _lastAgainstAt = null;
      if (_active) {
        _active = false;
        return const WrongWayUpdate(cleared: true, turned: true);
      }
      return const WrongWayUpdate(turned: true);
    }

    final conflict =
        demoForceConflict || (moving && flow == TrafficFlow.againstUs);
    if (conflict) _lastAgainstAt = now;

    if (_active) return _whileActive(now, flow);

    if (conflict) {
      _accumulated += step;
    } else if (!demoForceConflict && flow == TrafficFlow.withUs) {
      _accumulated = Duration.zero;
    } else {
      final since = _lastAgainstAt;
      if (since == null || now.difference(since) > maxEvidenceGap) {
        _accumulated = Duration.zero;
      }
    }

    if (_accumulated < _confirmDuration) return WrongWayUpdate.none;
    final lastConfirmed = _lastConfirmedAt;
    if (lastConfirmed != null && now.difference(lastConfirmed) < cooldown) {
      return WrongWayUpdate.none;
    }

    _active = true;
    _acknowledged = false;
    _accumulated = Duration.zero;
    _lastConfirmedAt = now;
    _lastVoiceAt = now;
    _repeats = 0;
    return const WrongWayUpdate(confirmed: true);
  }

  WrongWayUpdate _whileActive(DateTime now, TrafficFlow flow) {
    if (!demoForceConflict) {
      final since = _lastAgainstAt;
      final quiet = since == null || now.difference(since) > clearAfterQuiet;
      if (flow == TrafficFlow.withUs || quiet) {
        _active = false;
        _accumulated = Duration.zero;
        return const WrongWayUpdate(cleared: true);
      }
    }

    final lastVoice = _lastVoiceAt;
    if (_acknowledged ||
        _repeats >= maxVoiceRepeats ||
        (lastVoice != null && now.difference(lastVoice) < voiceRepeatEvery)) {
      return WrongWayUpdate.none;
    }
    _repeats++;
    _lastVoiceAt = now;
    return const WrongWayUpdate(repeatVoice: true);
  }

  /// Keeps a short heading history and reports a turn once.
  bool _turnDetected(DateTime now, double? heading, bool accurate) {
    if (heading == null || !accurate) return false;
    _headings
      ..add((at: now, heading: heading))
      ..removeWhere((h) => now.difference(h.at) > turnWindow);
    for (final h in _headings) {
      if (headingDelta(h.heading, heading) > turnDegrees) {
        _headings
          ..clear()
          ..add((at: now, heading: heading));
        return true;
      }
    }
    return false;
  }

  /// Smallest angle between two compass headings (0–180).
  static double headingDelta(double a, double b) {
    var d = (a - b).abs() % 360;
    if (d > 180) d = 360 - d;
    return d;
  }

  /// Geolocator: heading &lt; 0 or NaN means unavailable.
  static bool isHeadingUsable(double? heading, double? accuracyDeg) {
    if (heading == null || heading.isNaN || heading < 0) return false;
    if (accuracyDeg != null &&
        !accuracyDeg.isNaN &&
        accuracyDeg >= 0 &&
        accuracyDeg > maxHeadingAccuracyDeg) {
      return false;
    }
    return true;
  }
}
