import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/speed/overspeed_monitor.dart';
import '../../core/speed/speed_config.dart';
import '../../core/speed/speed_filter.dart';
import '../../core/speed/speed_limit_tracker.dart';
import '../../core/utils/speed_band.dart';
import '../../data/models/hazard_event.dart';
import '../../data/models/hazard_type.dart';
import '../../data/models/language_preference.dart';
import '../../data/models/traffic_sign.dart';
import '../../data/models/trip_record.dart';
import '../../data/services/camera_yolo_detector.dart';
import '../../data/services/gps_service.dart';
import '../../data/services/hazard_detector.dart';
import '../../data/services/sign_detector.dart';
import '../../data/services/tts_service.dart';
import '../../data/services/wrong_way_service.dart';
import '../screens/drive/models/drive_alert.dart';

enum DriveStatus {
  /// Not in a drive session.
  idle,

  /// GPS live; waiting for speed > [tripStartKph] before logging starts.
  arming,

  running,
  paused,
  finished,
}

/// Runs a live drive: GPS speed, distance, hazard detections, spoken alerts,
/// and a [TripRecord] when it ends.
///
/// Speed prefers real GPS. When GPS is unavailable (web / denied), a smooth
/// random-walk simulation keeps demos working.
class DriveProvider extends ChangeNotifier {
  DriveProvider({
    HazardDetector? detector,
    TtsService? tts,
    GpsService? gps,
    WrongWayService? wrongWay,
    SignDetector? signs,
    Random? random,
  }) : _detector = detector ?? SimulatedHazardDetector(),
       _tts = tts ?? TtsService(),
       _gps = gps ?? GpsService(),
       _wrongWay = wrongWay ?? WrongWayService(),
       _signs = signs ?? SignDetector(),
       _random = random ?? Random();

  final HazardDetector _detector;
  final SignDetector _signs;
  final TtsService _tts;
  final GpsService _gps;
  final WrongWayService _wrongWay;
  final Random _random;

  /// M7 FE-1: trip arms once speed exceeds this.
  static const tripStartKph = 5.0;

  /// Treat below this as stationary for auto-end.
  static const stationaryKph = 2.0;

  /// M7 FE-1: end after this long while nearly stopped.
  static const stationaryEndAfter = Duration(minutes: 5);

  /// M3: how long the sign card stays on screen.
  static const signCardDuration = Duration(seconds: 5);

  /// M3: don't speak a sign right after an overspeed warning.
  static const signAfterOverspeedGap = Duration(seconds: 6);

  /// M3 text: skip a text phrase when the sign model showed the same sign
  /// this recently (e.g. a STOP sign read both ways).
  static const textSameSignWindow = Duration(seconds: 15);

  StreamSubscription<HazardDetection>? _detectionSub;
  StreamSubscription<SignDetection>? _signSub;
  StreamSubscription<SignDetection>? _signReadingSub;
  StreamSubscription<TextSignReading>? _textSignSub;
  Timer? _signCardTimer;
  SignDetection? _lastSign;
  SignDetection? _visibleSign;
  TextSignReading? _visibleTextSign;
  StreamSubscription<GpsSample>? _gpsSub;
  Timer? _ticker;
  DateTime? _startedAt;
  DateTime? _stationarySince;

  DriveStatus _status = DriveStatus.idle;
  int _elapsedSeconds = 0;
  double _distanceMeters = 0;
  double _speedKph = 0;
  double _maxSpeedKph = 0;
  int _overspeedCount = 0;

  /// M4: every speed number comes from [SpeedConfig] (Settings + tuning
  /// defaults); see `lib/core/speed/`.
  SpeedConfig _speedConfig = const SpeedConfig();
  final SpeedFilter _speedFilter = SpeedFilter(const SpeedConfig());
  final OverspeedMonitor _overspeed = OverspeedMonitor(const SpeedConfig());
  final SpeedLimitTracker _limits = SpeedLimitTracker(const SpeedConfig());

  /// Index in [_speedWarnings] of the episode still in progress.
  int? _openWarning;

  /// M3/M4 trip log: signs shown (by title), limits read from signs, and
  /// each overspeed event with the limit in force.
  final Map<String, int> _signCounts = {};
  int _speedLimitsRead = 0;
  final List<SpeedWarning> _speedWarnings = [];
  bool _usingGps = false;
  bool _settingsVoicePreferred = true;
  bool _hazardAlerts = true;
  bool _wrongWayDemo = false;
  bool _pausedBySystem = false;
  DriveStatus? _resumeStatus;
  double? _lastHeadingDegrees;
  bool _lastHeadingAccurate = false;

  final List<HazardEvent> _events = [];
  final Map<HazardType, int> _counts = {};
  DriveAlert? _activeAlert;
  final List<DriveAlert> _alertQueue = [];
  int? _wrongWayConfirmSeconds;

  LanguagePreference _language = LanguagePreference.english;

  DriveStatus get status => _status;
  bool get isRunning => _status == DriveStatus.running;
  bool get isPaused => _status == DriveStatus.paused;
  bool get isArming => _status == DriveStatus.arming;
  int get elapsedSeconds => _elapsedSeconds;
  double get distanceMeters => _distanceMeters;
  double get speedKph => _speedKph;
  double get maxSpeedKph => _maxSpeedKph;
  int get overspeedCount => _overspeedCount;
  int get speedLimitKph => _limits.limitKph;

  /// M4: where the HUD limit came from (road-type default or a sign).
  SpeedLimitSource get speedLimitSource => _limits.source;

  /// M4: in a confirmed speeding episode (not just a GPS wobble).
  bool get isOverspeed => _overspeed.isSpeeding;

  /// M4: seconds into the current speeding episode, or null.
  int? get overspeedSeconds =>
      _overspeed.current?.secondsAt(DateTime.now());

  /// M4: GPS has no good fix recently, so speeding checks are paused.
  bool get gpsWeak =>
      _usingGps && !speedDemoMode && _speedFilter.isStale(DateTime.now());

  /// M4: Settings → Speed demo is driving the speed.
  bool get speedDemoMode => _speedConfig.demoMode;

  SpeedConfig get speedConfig => _speedConfig;
  bool get usingGps => _usingGps;
  bool get hazardAlertsEnabled => _hazardAlerts;
  DriveAlert? get activeAlert => _activeAlert;
  bool get wrongWayDemoMode => _wrongWayDemo;
  /// Seconds into M6 confirm window (demo or real), for HUD progress.
  int? get wrongWayConfirmSeconds => _wrongWayConfirmSeconds;
  bool get usingRealtimeModel {
    final d = _detector;
    return d is CameraYoloHazardDetector && d.usingRealtimeModel;
  }
  List<HazardEvent> get events => List.unmodifiable(_events);
  Map<HazardType, int> get counts => Map.unmodifiable(_counts);
  int get hazardCount => _events.length;

  /// Signs shown this drive, by title (M3 trip log).
  Map<String, int> get signCounts => Map.unmodifiable(_signCounts);
  int get signCount => _signCounts.values.fold(0, (sum, n) => sum + n);

  /// Most recent confirmed sign this drive (kept for M4 speed limits).
  SignDetection? get lastSign => _lastSign;

  /// Sign shown on the Drive card; cleared after [signCardDuration].
  SignDetection? get visibleSign => _visibleSign;

  /// English sign text shown on the Drive card when no model sign is
  /// showing; cleared after [signCardDuration].
  TextSignReading? get visibleTextSign => _visibleTextSign;

  /// Spoken alerts follow the voice setting and the in-session mute.
  /// Text-to-speech does not need the microphone.
  bool get voiceEnabled => _settingsVoicePreferred;

  SpeedBand get speedBand => SpeedBand.from(
        speedKph: _speedKph,
        limitKph: speedLimitKph.toDouble(),
        cautionRatio: _speedConfig.cautionRatio,
      );

  void didChangeAppLifecycleState(AppLifecycleState state) {
    final background = state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (background) {
      if (_status == DriveStatus.running || _status == DriveStatus.arming) {
        _resumeStatus = _status;
        _pausedBySystem = true;
        _status = DriveStatus.paused;
        _stationarySince = null;
        _updateWakelock();
        notifyListeners();
        unawaited(_suspendSensors());
      } else if (_status == DriveStatus.paused) {
        unawaited(_suspendSensors());
      }
      return;
    }

    if (state == AppLifecycleState.resumed &&
        _pausedBySystem &&
        _status == DriveStatus.paused) {
      _pausedBySystem = false;
      _status = _resumeStatus ?? DriveStatus.running;
      _resumeStatus = null;
      _updateWakelock();
      notifyListeners();
      unawaited(_resumeSensors());
    }
  }

  void _updateWakelock() {
    final hold =
        _status == DriveStatus.running || _status == DriveStatus.arming;
    if (hold) {
      unawaited(WakelockPlus.enable());
    } else {
      unawaited(WakelockPlus.disable());
    }
  }

  Future<void> _suspendSensors() async {
    await _detector.pauseCapture();
    if (_usingGps) await _gps.stop();
  }

  Future<void> _resumeSensors() async {
    if (_status != DriveStatus.running && _status != DriveStatus.arming) {
      return;
    }
    await _detector.resumeCapture();
    if (!_usingGps || _gps.isActive) return;
    final ok = await _gps.start();
    if (!ok || _gpsSub != null) return;
    _gpsSub = _gps.samples.listen(_onGpsSample);
  }

  Future<void> configure({
    required LanguagePreference language,
    required bool voiceEnabled,
    bool hazardAlerts = true,
    bool wrongWayDemoMode = false,
    SpeedConfig? speedConfig,
  }) async {
    _language = language;
    if (speedConfig != null) _applySpeedConfig(speedConfig);
    _settingsVoicePreferred = voiceEnabled;
    _hazardAlerts = hazardAlerts;
    _wrongWayDemo = wrongWayDemoMode;
    _wrongWay.demoForceConflict = wrongWayDemoMode;
    notifyListeners();
  }

  void _applySpeedConfig(SpeedConfig config) {
    _speedConfig = config;
    _speedFilter.config = config;
    _overspeed.config = config;
    _limits.config = config;
  }

  /// Mutes or unmutes spoken alerts for the current session only.
  void toggleVoice() {
    _settingsVoicePreferred = !_settingsVoicePreferred;
    if (!voiceEnabled) _tts.stop();
    notifyListeners();
  }

  Future<void> start() async {
    if (_status == DriveStatus.running || _status == DriveStatus.arming) {
      return;
    }

    _resetState();

    _usingGps = await _gps.start();
    if (_usingGps) {
      _gpsSub = _gps.samples.listen(_onGpsSample);
    } else {
      // Simulation: start rolling so Chrome / denied-GPS demos still work.
      _speedKph = 18 + _random.nextDouble() * 12;
    }
    _syncDetectorSpeed();

    // Opening Drive is the start. Don't wait for a second tap or for
    // speed to climb past the old arming threshold.
    await _ensureDetectorListening();
    await _beginActiveTrip(alreadyDetecting: true);

    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _pauseIfAlreadyBackgrounded();
  }

  /// Covers a background transition that arrived before [start] finished.
  void _pauseIfAlreadyBackgrounded() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      didChangeAppLifecycleState(state!);
    }
  }

  /// Manual override when GPS stays at 0 (indoor demo / parked test).
  Future<void> forceStartTrip() async {
    if (_status != DriveStatus.arming) return;
    await _beginActiveTrip(alreadyDetecting: true);
  }

  Future<void> _ensureDetectorListening() async {
    await _detector.start();
    await _detectionSub?.cancel();
    _detectionSub = _detector.detections.listen(_onDetection);
    await _startSignDetection();
    notifyListeners();
  }

  /// M3: shares camera frames from the M2 detector with the sign model.
  Future<void> _startSignDetection() async {
    await _signSub?.cancel();
    _signSub = null;
    await _signReadingSub?.cancel();
    _signReadingSub = null;
    await _textSignSub?.cancel();
    _textSignSub = null;
    final d = _detector;
    if (d is! CameraYoloHazardDetector) return;
    if (!await _signs.start()) return;
    _signSub = _signs.detections.listen(_onSign);
    _signReadingSub = _signs.readings.listen(_onSignReading);
    _textSignSub = _signs.textSigns.listen(_onTextSign);
    d.onFrameTap = _signs.onCameraFrame;
  }

  Future<void> _beginActiveTrip({bool alreadyDetecting = false}) async {
    if (_status == DriveStatus.running) return;

    _status = DriveStatus.running;
    _startedAt = DateTime.now();
    _stationarySince = null;
    _updateWakelock();
    notifyListeners();

    if (!alreadyDetecting) {
      await _ensureDetectorListening();
    }
  }

  void togglePause() {
    if (_status == DriveStatus.running) {
      _pausedBySystem = false;
      _resumeStatus = null;
      _status = DriveStatus.paused;
      _stationarySince = null;
      _updateWakelock();
      notifyListeners();
      unawaited(_suspendSensors());
    } else if (_status == DriveStatus.paused) {
      _pausedBySystem = false;
      _status = _resumeStatus ?? DriveStatus.running;
      _resumeStatus = null;
      _updateWakelock();
      notifyListeners();
      unawaited(_resumeSensors());
    }
  }

  /// Ends the drive and returns the recorded trip, or null if nothing usable
  /// was captured (e.g. stopped while still arming).
  Future<TripRecord?> stop() async {
    if (_status == DriveStatus.idle) return null;

    final wasArming = _status == DriveStatus.arming;
    _closeOverspeedEpisode(_overspeed.finish(DateTime.now()));
    _status = DriveStatus.finished;
    _updateWakelock();
    await _tearDownSensors();
    await _tts.stop();
    notifyListeners();

    if (wasArming || (_elapsedSeconds < 2 && _events.isEmpty)) {
      return null;
    }

    // Fallback hazards are scripted. They must not show up as a real trip.
    if (!usingRealtimeModel) return null;

    return TripRecord(
      id: (_startedAt ?? DateTime.now()).microsecondsSinceEpoch.toString(),
      startedAt: _startedAt ?? DateTime.now(),
      durationSeconds: _elapsedSeconds,
      distanceMeters: _distanceMeters,
      maxSpeedKph: _maxSpeedKph,
      overspeedCount: _overspeedCount,
      hazards: Map<HazardType, int>.from(_counts),
      signs: Map<String, int>.from(_signCounts),
      speedLimitsRead: _speedLimitsRead,
      speedWarnings: List<SpeedWarning>.from(_speedWarnings),
      secondsOverLimit: _overspeed.totalSecondsAt(DateTime.now()),
    );
  }

  Future<void> _tearDownSensors() async {
    await _detectionSub?.cancel();
    _detectionSub = null;
    await _gpsSub?.cancel();
    _gpsSub = null;
    _ticker?.cancel();
    _ticker = null;
    final d = _detector;
    if (d is CameraYoloHazardDetector) d.onFrameTap = null;
    await _signSub?.cancel();
    _signSub = null;
    await _signReadingSub?.cancel();
    _signReadingSub = null;
    await _textSignSub?.cancel();
    _textSignSub = null;
    _signCardTimer?.cancel();
    _visibleSign = null;
    _visibleTextSign = null;
    await _signs.stop();
    await _detector.stop();
    await _gps.stop();
  }

  void dismissActiveAlert() {
    _activeAlert = null;
    _promoteNextAlert();
    notifyListeners();
  }

  void _enqueueAlert(DriveAlert alert) {
    if (_activeAlert == null) {
      _activeAlert = alert;
      notifyListeners();
      return;
    }
    final current = _activeAlert!;
    if (alert.priority > current.priority) {
      _alertQueue.add(current);
      _activeAlert = alert;
    } else if (alert.priority == current.priority) {
      // Same kind of hazard: the newer one is the one on the road now.
      _activeAlert = alert;
    } else {
      _alertQueue.add(alert);
    }
    _alertQueue.sort((a, b) => b.priority.compareTo(a.priority));
    notifyListeners();
  }

  void _promoteNextAlert() {
    if (_alertQueue.isEmpty) {
      _activeAlert = null;
      return;
    }
    _activeAlert = _alertQueue.removeAt(0);
  }

  void clearAlert() => dismissActiveAlert();

  void clearOverspeedBanner() => dismissActiveAlert();

  void reset() {
    _resetState();
    _status = DriveStatus.idle;
    _pausedBySystem = false;
    _resumeStatus = null;
    _updateWakelock();
    notifyListeners();
  }

  void _syncDetectorSpeed() {
    final d = _detector;
    if (d is CameraYoloHazardDetector) d.speedKph = _speedKph;
  }

  void _resetState() {
    _elapsedSeconds = 0;
    _distanceMeters = 0;
    _speedKph = 0;
    _syncDetectorSpeed();
    _maxSpeedKph = 0;
    _overspeedCount = 0;
    _signCounts.clear();
    _speedLimitsRead = 0;
    _speedWarnings.clear();
    _openWarning = null;
    _speedFilter.reset();
    _overspeed.reset();
    _limits.reset();
    _events.clear();
    _counts.clear();
    _activeAlert = null;
    _alertQueue.clear();
    _wrongWayConfirmSeconds = null;
    _startedAt = null;
    _stationarySince = null;
    _usingGps = false;
    _pausedBySystem = false;
    _resumeStatus = null;
    _lastHeadingDegrees = null;
    _lastHeadingAccurate = false;
    _signCardTimer?.cancel();
    _lastSign = null;
    _visibleSign = null;
    _visibleTextSign = null;
    _wrongWay.reset();
    _wrongWay.demoForceConflict = _wrongWayDemo;
  }

  void _onGpsSample(GpsSample sample) {
    if (_status == DriveStatus.idle || _status == DriveStatus.finished) return;
    if (_status == DriveStatus.paused) return;

    // M4: filtered speed (accuracy check, spike removal, smoothing).
    _speedFilter.add(
      SpeedFix(
        at: sample.at ?? DateTime.now(),
        latitude: sample.latitude,
        longitude: sample.longitude,
        speedKph: sample.speedAvailable ? sample.speedKph : null,
        horizontalAccuracyM: sample.horizontalAccuracyM,
        speedAccuracyMps: sample.speedAccuracyMps,
      ),
    );
    if (!speedDemoMode) {
      _speedKph = _speedFilter.speedKph;
      _syncDetectorSpeed();
      if (_speedKph > _maxSpeedKph) _maxSpeedKph = _speedKph;
    }
    _lastHeadingDegrees = sample.headingDegrees;
    _lastHeadingAccurate = WrongWayService.isHeadingUsable(
      sample.headingDegrees,
      sample.headingAccuracyDeg,
    );

    if (_status == DriveStatus.arming && _speedKph >= tripStartKph) {
      unawaited(_beginActiveTrip(alreadyDetecting: true));
      return;
    }

    notifyListeners();
  }

  void _tick() {
    if (_status == DriveStatus.arming) {
      // Still show live GPS speed while waiting to roll.
      notifyListeners();
      return;
    }
    if (_status != DriveStatus.running) return;

    _elapsedSeconds++;

    if (speedDemoMode) {
      // M4 demo: simulated speed that goes over the limit (Settings).
      _speedKph = demoSpeedKph(
        second: _elapsedSeconds,
        limitKph: speedLimitKph,
        config: _speedConfig,
      );
      _syncDetectorSpeed();
      if (_speedKph > _maxSpeedKph) _maxSpeedKph = _speedKph;
    } else if (!_usingGps) {
      // Indoor tests have no GPS. Wander well under the limit so overspeed
      // banners do not fire while you point the camera at a screen.
      final drift = (_random.nextDouble() - 0.5) * 4;
      final top = (speedLimitKph - _speedConfig.demoUnderKph).toDouble();
      final floor = top / 2;
      _speedKph = (_speedKph + drift).clamp(floor, top < floor ? floor : top);
      _syncDetectorSpeed();
      if (_speedKph > _maxSpeedKph) _maxSpeedKph = _speedKph;
    }

    // Integrate distance for this 1-second slice.
    _distanceMeters += _speedKph * 1000 / 3600;

    // M4: a sign limit expires after a distance or time without a new sign.
    _limits.update(odometerM: _distanceMeters, now: DateTime.now());
    _handleOverspeedLogic(DateTime.now());

    // M6: one tick per second so confirm timers stay accurate.
    _handleWrongWayLogic(
      headingDegrees: _lastHeadingDegrees,
      headingAccurate: _lastHeadingAccurate,
    );

    _checkStationaryAutoEnd();
    notifyListeners();
  }

  void _handleWrongWayLogic({
    required double? headingDegrees,
    required bool headingAccurate,
  }) {
    if (_status != DriveStatus.running) {
      _wrongWayConfirmSeconds = null;
      return;
    }

    final now = DateTime.now();
    final shouldAlert = _wrongWay.tick(
      tripActive: true,
      speedKph: _speedKph,
      now: now,
      headingDegrees: headingDegrees,
      headingAccurate: headingAccurate,
    );
    _wrongWayConfirmSeconds = _wrongWay.conflictElapsedSeconds(now);

    if (!shouldAlert) return;

    final event = HazardEvent(
      type: HazardType.wrongWay,
      at: now,
      confidence: 1,
      speedKph: _speedKph,
    );
    _events.add(event);
    _counts[HazardType.wrongWay] = (_counts[HazardType.wrongWay] ?? 0) + 1;
    _wrongWayConfirmSeconds = null;

    if (!_hazardAlerts) return;

    _enqueueAlert(DriveAlert.hazard(event));
    if (voiceEnabled) {
      unawaited(_tts.announceHazard(HazardType.wrongWay, _language));
    }
  }

  /// M4: speeding episodes, banner and voice ([OverspeedMonitor]).
  void _handleOverspeedLogic(DateTime now) {
    final signalOk =
        speedDemoMode || (_usingGps && !_speedFilter.isStale(now));
    final update = _overspeed.update(
      speedKph: _speedKph,
      limitKph: speedLimitKph,
      limitFromSign: _limits.fromSign,
      now: now,
      signalOk: signalOk,
    );

    final started = update.started;
    if (started != null) {
      _overspeedCount++;
      _speedWarnings.add(
        SpeedWarning(
          limitKph: started.limitKph,
          speedKph: started.peakSpeedKph,
          limitFromSign: started.limitFromSign,
        ),
      );
      _openWarning = _speedWarnings.length - 1;
      if (_speedConfig.alertsEnabled) {
        _enqueueAlert(
          DriveAlert.overspeed(
            speedKph: _speedKph,
            limitKph: started.limitKph,
          ),
        );
      }
    }
    _closeOverspeedEpisode(update.ended);

    if (update.voice == OverspeedVoice.none) return;
    if (!_speedConfig.alertsEnabled || !voiceEnabled) return;
    unawaited(
      _tts.announceOverspeed(
        _language,
        limitKph: speedLimitKph,
        severe: update.voice == OverspeedVoice.severe,
      ),
    );
  }

  /// Writes the finished episode's length and peak into its trip warning.
  void _closeOverspeedEpisode(OverspeedEpisode? ended) {
    final index = _openWarning;
    if (ended == null || index == null || index >= _speedWarnings.length) {
      return;
    }
    _speedWarnings[index] = _speedWarnings[index].finished(
      durationSeconds: ended.secondsAt(ended.endedAt ?? DateTime.now()),
      peakSpeedKph: ended.peakSpeedKph,
    );
    _openWarning = null;
  }

  void _checkStationaryAutoEnd() {
    if (_speedKph >= stationaryKph) {
      _stationarySince = null;
      return;
    }

    _stationarySince ??= DateTime.now();
    if (DateTime.now().difference(_stationarySince!) >= stationaryEndAfter) {
      unawaited(_autoEnd());
    }
  }

  Future<void> _autoEnd() async {
    if (_status != DriveStatus.running) return;
    _autoEnded = true;
    final trip = await stop();
    _completedTrip = trip;
    notifyListeners();
  }

  bool _autoEnded = false;
  TripRecord? _completedTrip;

  /// Consumed by DriveScreen after an automatic stop.
  bool get didAutoEnd => _autoEnded;

  TripRecord? takeCompletedTrip() {
    final trip = _completedTrip;
    _completedTrip = null;
    _autoEnded = false;
    return trip;
  }

  void _onDetection(HazardDetection detection) {
    if (_status == DriveStatus.idle ||
        _status == DriveStatus.finished ||
        _status == DriveStatus.paused) {
      return;
    }
    // Never count or speak unless the live TFLite model is running.
    if (!usingRealtimeModel) return;

    // First detection while waiting for motion → start the trip (good for demos).
    if (_status == DriveStatus.arming) {
      _status = DriveStatus.running;
      _startedAt = DateTime.now();
      _stationarySince = null;
      _updateWakelock();
    }

    final eta = _etaSeconds(detection.range);
    final event = HazardEvent(
      type: detection.type,
      at: DateTime.now(),
      confidence: detection.confidence,
      speedKph: _speedKph,
      range: detection.range,
      etaSeconds: eta,
    );
    _events.add(event);
    _counts[detection.type] = (_counts[detection.type] ?? 0) + 1;

    if (!_hazardAlerts) {
      notifyListeners();
      return;
    }

    _enqueueAlert(DriveAlert.hazard(event));

    if (voiceEnabled) {
      // Extra guard against bilingual double-spam from rapid events.
      unawaited(
        _tts.announceHazard(
          detection.type,
          _language,
          range: detection.range,
          etaSeconds: eta,
        ),
      );
    }
  }

  /// Band plus GPS speed, not a measured range. Null when nearly stopped.
  int? _etaSeconds(HazardRange? range) {
    if (range == null || _speedKph < 5) return null;
    final assumeM = switch (range) {
      HazardRange.near => 10.0,
      HazardRange.mid => 25.0,
      HazardRange.far => 45.0,
    };
    final sec = assumeM / (_speedKph / 3.6);
    return sec.round().clamp(2, 15);
  }

  bool get _signsActive =>
      _status != DriveStatus.idle &&
      _status != DriveStatus.finished &&
      _status != DriveStatus.paused;

  void _onSign(SignDetection sign) {
    if (!_signsActive) return;

    _countSign(sign.sign.title);
    _showSignCard(sign);
    notifyListeners();

    if (sign.sign.action != SignAction.speak || !_signMayTalk) return;
    unawaited(
      _tts.announceSign(
        _language,
        english: sign.sign.english,
        urdu: sign.sign.urdu,
      ),
    );
  }

  /// OCR results from [SignDetector.readings].
  void _onSignReading(SignDetection reading) {
    if (!_signsActive) return;

    final limit = reading.ocrSpeedLimit;
    if (reading.sign.isSpeedLimitCandidate) {
      // M4: only an OCR-read number changes the limit, never the label.
      if (limit == null) return;
      _applySignLimit(limit);
      _showSignCard(reading);
      notifyListeners();
      if (_signMayTalk) {
        unawaited(_tts.announceSpeedLimit(_language, limitKph: limit));
      }
      return;
    }

    // Other signs: add the OCR text to the card already on screen. Raw OCR
    // text is never spoken (too noisy).
    final visible = _visibleSign;
    if (visible == null || !visible.sameSightingAs(reading)) return;
    _visibleSign = reading;
    _lastSign = reading;
    notifyListeners();
  }

  /// M3 text: English sign text confirmed by OCR (phrases and text-board
  /// speed limits) from [SignDetector.textSigns].
  void _onTextSign(TextSignReading reading) {
    if (!_signsActive) return;

    final limit = reading.speedLimit;
    if (limit != null) {
      // M4: a text board like "SPEED LIMIT 60" sets the limit too.
      _applySignLimit(limit);
      _showTextCard(reading);
      notifyListeners();
      if (_signMayTalk) {
        unawaited(_tts.announceSpeedLimit(_language, limitKph: limit));
      }
      return;
    }

    final phrase = reading.phrase;
    if (phrase == null) return;
    final last = _lastSign;
    final sameAsModelSign =
        phrase.relatedSign != null &&
        last != null &&
        last.sign.classLabel == phrase.relatedSign &&
        reading.at.difference(last.at) < textSameSignWindow;
    if (sameAsModelSign) return;

    _countSign(phrase.title);
    _showTextCard(reading);
    notifyListeners();
    if (!phrase.speak || !_signMayTalk) return;
    unawaited(
      _tts.announceSign(
        _language,
        english: phrase.english,
        urdu: phrase.urdu,
      ),
    );
  }

  /// M4: a limit read from a sign becomes the HUD limit and is logged.
  void _applySignLimit(int limit) {
    _limits.setFromSign(
      limit,
      odometerM: _distanceMeters,
      now: DateTime.now(),
    );
    _speedLimitsRead++;
    _countSign('Speed limit $limit');
  }

  void _countSign(String title) {
    _signCounts[title] = (_signCounts[title] ?? 0) + 1;
  }

  void _showTextCard(TextSignReading reading) {
    _visibleSign = null;
    _visibleTextSign = reading;
    _signCardTimer?.cancel();
    _signCardTimer = Timer(signCardDuration, () {
      if (!identical(_visibleTextSign, reading)) return;
      _visibleTextSign = null;
      notifyListeners();
    });
  }

  void _showSignCard(SignDetection sign) {
    _lastSign = sign;
    _visibleSign = sign;
    _visibleTextSign = null;
    _signCardTimer?.cancel();
    _signCardTimer = Timer(signCardDuration, () {
      final visible = _visibleSign;
      if (visible == null || !visible.sameSightingAs(sign)) return;
      _visibleSign = null;
      notifyListeners();
    });
  }

  /// Signs don't talk right after an overspeed warning (hazards are
  /// handled inside [TtsService.announceSign]).
  bool get _signMayTalk {
    if (!voiceEnabled) return false;
    final lastOverspeed = _overspeed.lastVoiceAt;
    return lastOverspeed == null ||
        DateTime.now().difference(lastOverspeed) >= signAfterOverspeedGap;
  }

  @override
  void dispose() {
    _detectionSub?.cancel();
    _signSub?.cancel();
    _signReadingSub?.cancel();
    _textSignSub?.cancel();
    _signCardTimer?.cancel();
    final d = _detector;
    if (d is CameraYoloHazardDetector) d.onFrameTap = null;
    _signs.dispose();
    _gpsSub?.cancel();
    _ticker?.cancel();
    _detector.dispose();
    _gps.dispose();
    _tts.stop();
    unawaited(WakelockPlus.disable());
    super.dispose();
  }
}
