import 'speed_config.dart';

/// Which spoken warning to give now, if any.
enum OverspeedVoice {
  none,

  /// "Slow down. Speed limit is 60."
  warn,

  /// Far over the limit: "Slow down now."
  severe,
}

/// One continuous period of speeding (M4 event for M7 logging).
class OverspeedEpisode {
  OverspeedEpisode({
    required this.limitKph,
    required this.limitFromSign,
    required this.startedAt,
    required double speedKph,
  }) : peakSpeedKph = speedKph;

  final int limitKph;
  final bool limitFromSign;
  final DateTime startedAt;
  double peakSpeedKph;
  DateTime? endedAt;

  /// Seconds speeding so far (or in total once ended).
  int secondsAt(DateTime now) =>
      (endedAt ?? now).difference(startedAt).inSeconds;

  /// Highest km/h above the limit.
  double get peakOverKph => peakSpeedKph - limitKph;
}

/// What happened in one [OverspeedMonitor.update].
class OverspeedUpdate {
  const OverspeedUpdate({
    this.started,
    this.ended,
    this.voice = OverspeedVoice.none,
  });

  /// A new episode began in this update.
  final OverspeedEpisode? started;

  /// The episode that finished in this update.
  final OverspeedEpisode? ended;

  /// Spoken warning to give now.
  final OverspeedVoice voice;

  static const nothing = OverspeedUpdate();
}

/// Decides when the driver is really speeding and when to say so
/// (SRS MOD-04 "smart cooldown").
///
/// - An episode **starts** only after [SpeedConfig.enterAfter] above
///   limit + tolerance, and **ends** after [SpeedConfig.exitAfter] at or
///   under the limit, so GPS wobble around the limit is one event, not many.
/// - Voice: once at the start, then every [SpeedConfig.repeatVoiceEvery]
///   only while still over; escalates to [OverspeedVoice.severe] when
///   [SpeedConfig.severeOverKph] over. Silent while the GPS is weak.
///
/// Pure Dart; call [update] about once a second.
class OverspeedMonitor {
  OverspeedMonitor(this.config);

  SpeedConfig config;

  OverspeedEpisode? _current;
  DateTime? _aboveSince;
  DateTime? _belowSince;
  DateTime? _lastVoiceAt;
  bool _severeSpoken = false;
  int _finishedSeconds = 0;

  OverspeedEpisode? get current => _current;
  bool get isSpeeding => _current != null;

  /// When the last spoken warning was given (other voices wait after it).
  DateTime? get lastVoiceAt => _lastVoiceAt;

  /// Total seconds spent speeding this trip.
  int totalSecondsAt(DateTime now) =>
      _finishedSeconds + (_current?.secondsAt(now) ?? 0);

  OverspeedUpdate update({
    required double speedKph,
    required int limitKph,
    required bool limitFromSign,
    required DateTime now,
    required bool signalOk,
  }) {
    final threshold = limitKph + config.toleranceKph;
    final episode = _current;

    if (episode == null) {
      if (!signalOk || speedKph <= threshold) {
        _aboveSince = null;
        return OverspeedUpdate.nothing;
      }
      final since = _aboveSince ??= now;
      if (now.difference(since) < config.enterAfter) {
        return OverspeedUpdate.nothing;
      }
      final started = OverspeedEpisode(
        limitKph: limitKph,
        limitFromSign: limitFromSign,
        startedAt: since,
        speedKph: speedKph,
      );
      _current = started;
      _aboveSince = null;
      _belowSince = null;
      final voice = _severity(speedKph, limitKph);
      _lastVoiceAt = now;
      _severeSpoken = voice == OverspeedVoice.severe;
      return OverspeedUpdate(started: started, voice: voice);
    }

    if (signalOk && speedKph > episode.peakSpeedKph) {
      episode.peakSpeedKph = speedKph;
    }

    // End after a steady spell at or under the limit (not the tolerance,
    // so the driver has to actually slow down).
    if (signalOk && speedKph <= limitKph) {
      final since = _belowSince ??= now;
      if (now.difference(since) >= config.exitAfter) {
        episode.endedAt = since;
        _finishedSeconds += episode.secondsAt(now);
        _current = null;
        _belowSince = null;
        return OverspeedUpdate(ended: episode);
      }
      return OverspeedUpdate.nothing;
    }
    _belowSince = null;

    if (!signalOk || speedKph <= threshold) return OverspeedUpdate.nothing;

    final last = _lastVoiceAt;
    final severity = _severity(speedKph, limitKph);
    final sinceVoice = last == null ? null : now.difference(last);
    final escalate = severity == OverspeedVoice.severe &&
        !_severeSpoken &&
        (sinceVoice == null || sinceVoice >= config.severeEscalationGap);
    final repeat = sinceVoice == null || sinceVoice >= config.repeatVoiceEvery;
    if (!escalate && !repeat) return OverspeedUpdate.nothing;

    _lastVoiceAt = now;
    if (severity == OverspeedVoice.severe) _severeSpoken = true;
    return OverspeedUpdate(voice: severity);
  }

  OverspeedVoice _severity(double speedKph, int limitKph) =>
      speedKph - limitKph >= config.severeOverKph
          ? OverspeedVoice.severe
          : OverspeedVoice.warn;

  /// Ends an open episode now (trip stop), returning it.
  OverspeedEpisode? finish(DateTime now) {
    final episode = _current;
    if (episode == null) return null;
    episode.endedAt = now;
    _finishedSeconds += episode.secondsAt(now);
    _current = null;
    return episode;
  }

  void reset() {
    _current = null;
    _aboveSince = null;
    _belowSince = null;
    _lastVoiceAt = null;
    _severeSpoken = false;
    _finishedSeconds = 0;
  }
}
