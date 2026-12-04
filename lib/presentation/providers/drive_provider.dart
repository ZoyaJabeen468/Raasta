import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/utils/speed_band.dart';
import '../../data/models/hazard_event.dart';
import '../../data/models/hazard_type.dart';
import '../../data/models/language_preference.dart';
import '../../data/models/traffic_sign.dart';
import '../../data/models/trip_record.dart';
import '../../data/models/vehicle_observation.dart';
import '../../data/services/camera_yolo_detector.dart';
import '../../data/services/gps_service.dart';
import '../../data/services/hazard_detector.dart';
import '../../data/services/hazard_map.dart';
import '../../data/services/road_zone.dart';
import '../../data/services/sign_detector.dart';
import '../../data/services/traffic_flow_estimator.dart';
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
    TrafficFlowEstimator? trafficFlow,
    SignDetector? signs,
    Random? random,
    VoidCallback? haptic,
    HazardMap? hazardMap,
  }) : _hazardMap = hazardMap ?? HazardMap(LocalHazardMapStore()),
       _detector = detector ?? SimulatedHazardDetector(),
       _tts = tts ?? TtsService(),
       _gps = gps ?? GpsService(),
       _wrongWay = wrongWay ?? WrongWayService(),
       _flow = trafficFlow ?? TrafficFlowEstimator(),
       _signs = signs ?? SignDetector(),
       _random = random ?? Random(),
       _haptic = haptic ?? _defaultHaptic;

  final HazardDetector _detector;
  final HazardMap _hazardMap;
  final SignDetector _signs;
  final TtsService _tts;
  final GpsService _gps;
  final WrongWayService _wrongWay;
  final TrafficFlowEstimator _flow;
  final Random _random;
  final VoidCallback _haptic;

  static void _defaultHaptic() => unawaited(HapticFeedback.heavyImpact());

  /// Fallback until a speed-limit sign is confirmed this trip.
  static const defaultSpeedLimitKph = 60;

  /// Voice when speed exceeds limit by this margin (km/h).
  static const overspeedMarginKph = 3;

  /// Minimum gap between overspeed voice alerts.
  static const overspeedCooldown = Duration(seconds: 45);

  /// M7 FE-1: trip arms once speed exceeds this.
  static const tripStartKph = 5.0;

  /// Treat below this as stationary for auto-end.
  static const stationaryKph = 2.0;

  /// M7 FE-1: end after this long while nearly stopped.
  static const stationaryEndAfter = Duration(minutes: 5);

  /// M3: how long the sign card stays on screen.
  static const signCardDuration = Duration(seconds: 8);

  /// M3: don't speak a sign right after an overspeed warning.
  static const signAfterOverspeedGap = Duration(seconds: 6);

  StreamSubscription<HazardDetection>? _detectionSub;
  StreamSubscription<SignDetection>? _signSub;
  StreamSubscription<SignDetection>? _signReadingSub;
  Timer? _signCardTimer;
  SignDetection? _lastSign;
  SignDetection? _visibleSign;
  StreamSubscription<GpsSample>? _gpsSub;
  Timer? _ticker;
  DateTime? _startedAt;
  DateTime? _lastOverspeedVoiceAt;
  DateTime? _stationarySince;

  DriveStatus _status = DriveStatus.idle;
  int _elapsedSeconds = 0;
  double _distanceMeters = 0;
  double _speedKph = 0;
  double _maxSpeedKph = 0;
  int _speedLimitKph = defaultSpeedLimitKph;
  int _overspeedCount = 0;
  int _overspeedSeconds = 0;
  bool _wasOverspeed = false;
  bool _usingGps = false;
  bool _settingsVoicePreferred = true;
  bool _hazardAlerts = true;
  bool _wrongWayDemo = false;
  bool _wrongWayVideoTest = false;
  bool _signDetection = false;
  bool _pausedBySystem = false;
  DriveStatus? _resumeStatus;
  double? _lastHeadingDegrees;
  bool _lastHeadingAccurate = false;

  final List<HazardEvent> _events = [];
  final Map<HazardType, int> _counts = {};
  DriveAlert? _activeAlert;
  final List<DriveAlert> _alertQueue = [];
  int? _wrongWaySecondsLeft;
  bool _wrongWayActive = false;
  TrafficFlowReading _flowReading = TrafficFlowReading.none;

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
  int get overspeedSeconds => _overspeedSeconds;
  int get speedLimitKph => _speedLimitKph;
  bool get isOverspeed => _speedKph > speedLimitKph;
  bool get usingGps => _usingGps;
  bool get hazardAlertsEnabled => _hazardAlerts;
  DriveAlert? get activeAlert => _activeAlert;
  bool get wrongWayDemoMode => _wrongWayDemo;

  /// M6 video test: simulated speed counts, so a video on a screen can
  /// trigger the real camera check. Its events are not saved.
  bool get wrongWayVideoTest => _wrongWayVideoTest;
  bool get signDetectionEnabled => _signDetection;
  /// Seconds until an M6 warning can fire (demo or real), for the HUD chip.
  int? get wrongWaySecondsLeft => _wrongWaySecondsLeft;

  /// M6 FE-5: a confirmed wrong-way warning is on screen.
  bool get wrongWayActive => _wrongWayActive;

  /// The driver tapped the warning: show the compact banner, no voice.
  bool get wrongWayAcknowledged => _wrongWay.isAcknowledged;

  /// M6 FE-2: latest traffic-flow judgement from the camera.
  TrafficFlowReading get trafficFlow => _flowReading;

  bool get usingRealtimeModel {
    final d = _detector;
    return d is CameraYoloHazardDetector && d.usingRealtimeModel;
  }
  List<HazardEvent> get events => List.unmodifiable(_events);
  Map<HazardType, int> get counts => Map.unmodifiable(_counts);
  int get hazardCount => _events.length;

  /// Most recent confirmed sign this drive (kept for M4 speed limits).
  SignDetection? get lastSign => _lastSign;

  /// Sign shown on the Drive card; cleared after [signCardDuration].
  SignDetection? get visibleSign => _visibleSign;

  double get signDebugPeak => _signs.debugPeakScore;
  String get signDebugLabel => _signs.debugPeakLabel;

  /// Spoken alerts follow the voice setting and the in-session mute.
  /// Text-to-speech does not need the microphone.
  bool get voiceEnabled => _settingsVoicePreferred;

  SpeedBand get speedBand => SpeedBand.from(
        speedKph: _speedKph,
        limitKph: speedLimitKph.toDouble(),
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
    bool wrongWayVideoTest = false,
    bool signDetection = false,
  }) async {
    _signDetection = signDetection;
    _wrongWayVideoTest = wrongWayVideoTest;
    _language = language;
    _settingsVoicePreferred = voiceEnabled;
    _hazardAlerts = hazardAlerts;
    _wrongWayDemo = wrongWayDemoMode;
    _wrongWay.demoForceConflict = wrongWayDemoMode;
    notifyListeners();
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

    // M7: camera and alerts start now. With GPS the trip itself (clock,
    // distance, counts) starts at [tripStartKph]; "Start now" overrides.
    // Without GPS (indoor demo) there is no speed to wait for.
    await _ensureDetectorListening();
    if (_usingGps) {
      _status = DriveStatus.arming;
      _updateWakelock();
      notifyListeners();
    } else {
      await _beginActiveTrip(alreadyDetecting: true);
    }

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
    final d = _detector;
    // M6: vehicle facing from the same camera model (Pass 6 only).
    if (d is CameraYoloHazardDetector) d.onVehicles = addVehicleFrame;
    await _startSignDetection();
    notifyListeners();
  }

  /// M3: shares camera frames from the M2 detector with the sign model.
  Future<void> _startSignDetection() async {
    await _signSub?.cancel();
    _signSub = null;
    await _signReadingSub?.cancel();
    _signReadingSub = null;
    // Settings → Traffic sign detection. Off: no sign model, OCR or cards.
    if (!_signDetection) return;
    final d = _detector;
    if (d is! CameraYoloHazardDetector) return;
    if (!await _signs.start()) return;
    unawaited(_tts.warmUp());
    _signSub = _signs.detections.listen(_onSign);
    _signReadingSub = _signs.readings.listen(_onSignReading);
    d.onFrameTap = _signs.onCameraFrame;
  }

  Future<void> _beginActiveTrip({bool alreadyDetecting = false}) async {
    if (_status == DriveStatus.running) return;

    _status = DriveStatus.running;
    _startedAt = DateTime.now();
    _stationarySince = null;
    _updateWakelock();
    notifyListeners();
    unawaited(_startHazardMemory());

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
      overspeedSeconds: _overspeedSeconds,
      hazards: Map<HazardType, int>.from(_counts),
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
    if (d is CameraYoloHazardDetector) {
      d.onFrameTap = null;
      d.onVehicles = null;
    }
    await _signSub?.cancel();
    _signSub = null;
    await _signReadingSub?.cancel();
    _signReadingSub = null;
    _signCardTimer?.cancel();
    _visibleSign = null;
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
    // Same sighting (sign + later OCR) updates in place, no second toast.
    if (_activeAlert?.id == alert.id) {
      _activeAlert = alert;
      notifyListeners();
      return;
    }
    final queued = _alertQueue.indexWhere((a) => a.id == alert.id);
    if (queued >= 0) {
      _alertQueue[queued] = alert;
      notifyListeners();
      return;
    }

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
    _overspeedSeconds = 0;
    _wasOverspeed = false;
    _events.clear();
    _counts.clear();
    _activeAlert = null;
    _alertQueue.clear();
    _wrongWaySecondsLeft = null;
    _startedAt = null;
    _lastOverspeedVoiceAt = null;
    _stationarySince = null;
    _usingGps = false;
    _pausedBySystem = false;
    _resumeStatus = null;
    _lastHeadingDegrees = null;
    _lastHeadingAccurate = false;
    _signCardTimer?.cancel();
    _lastSign = null;
    _visibleSign = null;
    _speedLimitKph = defaultSpeedLimitKph;
    _wrongWay.reset();
    _wrongWay.demoForceConflict = _wrongWayDemo;
    _flow.reset();
    _flowReading = TrafficFlowReading.none;
    _wrongWayActive = false;
    _crowdUntil = null;
    _memoryWarnedAt.clear();
  }

  void _onGpsSample(GpsSample sample) {
    if (_status == DriveStatus.idle || _status == DriveStatus.finished) return;
    if (_status == DriveStatus.paused) return;

    _speedKph = sample.speedKph.clamp(0, 200);
    _syncDetectorSpeed();
    if (_speedKph > _maxSpeedKph) _maxSpeedKph = _speedKph;
    _lastHeadingDegrees = sample.headingDegrees;
    _lastHeadingAccurate = WrongWayService.isHeadingUsable(
      sample.headingDegrees,
      sample.headingAccuracyDeg,
    );
    _lastLatitude = sample.latitude;
    _lastLongitude = sample.longitude;
    if (_status == DriveStatus.running) _checkHazardMemory(sample);

    if (_status == DriveStatus.arming && _speedKph >= tripStartKph) {
      unawaited(_beginActiveTrip(alreadyDetecting: true));
      return;
    }

    _handleOverspeedLogic();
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

    if (!_usingGps) {
      // Indoor tests have no GPS. Keep speed under the 60 km/h limit so
      // overspeed banners do not fire while you point the camera at a screen.
      final drift = (_random.nextDouble() - 0.5) * 4;
      _speedKph = (_speedKph + drift).clamp(28, 48);
      _syncDetectorSpeed();
      if (_speedKph > _maxSpeedKph) _maxSpeedKph = _speedKph;
    }

    // Integrate distance for this 1-second slice.
    _distanceMeters += _speedKph * 1000 / 3600;

    // M7: time over the limit feeds the safety score. Real GPS speed only,
    // same rule as the overspeed alert.
    if (_usingGps && isOverspeed) _overspeedSeconds++;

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
      _wrongWaySecondsLeft = null;
      return;
    }

    final now = DateTime.now();
    _flowReading = _flow.read(now);
    final update = _wrongWay.tick(
      now: now,
      speedKph: _speedKph,
      speedReliable: _usingGps || _wrongWayVideoTest,
      flow: _flowReading.flow,
      headingDegrees: headingDegrees,
      headingAccurate: headingAccurate,
    );
    _wrongWaySecondsLeft = _wrongWay.secondsUntilAlert(now);

    if (update.turned) {
      // New road after a turn: old sightings say nothing about it.
      _flow.reset();
      _flowReading = TrafficFlowReading.none;
    }
    if (update.cleared) _wrongWayActive = false;

    if (update.confirmed) {
      // Demo / video-test events are shown and spoken but never saved as
      // real history.
      if (!_wrongWayDemo && !_wrongWayVideoTest) {
        _events.add(
          HazardEvent(
            type: HazardType.wrongWay,
            at: now,
            confidence: 1,
            speedKph: _speedKph,
          ),
        );
        _counts[HazardType.wrongWay] =
            (_counts[HazardType.wrongWay] ?? 0) + 1;
      }
      if (!_hazardAlerts) return;
      _wrongWayActive = true;
      _warnWrongWay();
      return;
    }

    if (update.repeatVoice && _wrongWayActive) _warnWrongWay();
  }

  void _warnWrongWay() {
    _haptic();
    if (voiceEnabled) unawaited(_tts.announceWrongWay(_language));
  }

  /// M6 FE-1: one inference worth of vehicles from the camera model.
  void addVehicleFrame(VehicleFrame frame) {
    if (_status != DriveStatus.running) return;
    _flow.add(frame);
  }

  /// The driver tapped the wrong-way warning.
  /// Voice stops and the full-screen warning shrinks to a banner; in demo
  /// mode the warning ends.
  void acknowledgeWrongWay() {
    if (!_wrongWayActive) return;
    _wrongWay.acknowledge();
    _wrongWayActive = _wrongWay.isActive;
    unawaited(_tts.stop());
    notifyListeners();
  }

  void _handleOverspeedLogic() {
    if (!_usingGps) return;
    final over = _speedKph > speedLimitKph;
    if (over && !_wasOverspeed) {
      _overspeedCount++;
      _enqueueAlert(
        DriveAlert.overspeed(
          speedKph: _speedKph,
          limitKph: speedLimitKph,
        ),
      );
    }
    _wasOverspeed = over;

    // Voice only when over by a margin, with cooldown (M4 FE-4 / FE-5).
    final shouldWarn =
        _speedKph > speedLimitKph + overspeedMarginKph && voiceEnabled;
    if (!shouldWarn) return;

    final now = DateTime.now();
    final last = _lastOverspeedVoiceAt;
    if (last != null && now.difference(last) < overspeedCooldown) return;

    _lastOverspeedVoiceAt = now;
    unawaited(
      _tts.announceOverspeed(_language, limitKph: speedLimitKph),
    );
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
    final trip = await stop();
    // Raise the flag only once the trip exists. stop() notifies on its own
    // way out; with the flag already up, DriveScreen took a null trip,
    // closed without a summary, and the trip was lost.
    _completedTrip = trip;
    _autoEnded = true;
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

    // M7: while waiting to move (GPS on, under 5 km/h) alerts still work,
    // but nothing is logged: the trip starts when the car moves.
    final logging = _status == DriveStatus.running;

    final now = DateTime.now();
    final eta = _etaSeconds(detection.range);

    // People and animals (T4): where they stand, how close, crowd or not.
    var life = LifeAlert.normal;
    if (detection.type.isLifeHazard) {
      life = RoadZone.decide(
        type: detection.type,
        placement: RoadZone.placementOf(detection),
        range: detection.range,
        etaSeconds: eta,
        speedKph: _speedKph,
        groupCount: detection.groupCount,
        confidence: detection.confidence,
        crowdInView: _crowdUntil != null && now.isBefore(_crowdUntil!),
      );
      if (life == LifeAlert.crowd) _crowdUntil = now.add(crowdHold);
    }

    final event = HazardEvent(
      type: detection.type,
      at: now,
      confidence: detection.confidence,
      speedKph: _speedKph,
      range: detection.range,
      etaSeconds: eta,
      groupCount: detection.groupCount,
      roadside: life == LifeAlert.roadside,
      urgent: life == LifeAlert.urgent,
      crowd: life == LifeAlert.crowd,
      unsureAnimal: detection.unsureAnimal,
    );
    // Every confirmed hazard counts for the trip log (A8), spoken or not.
    if (logging) {
      _events.add(event);
      // An unsure animal was announced as "Animal": the summary says so too,
      // not the species the model leaned to.
      final key = detection.unsureAnimal && detection.type.emoji != null
          ? HazardType.animal
          : detection.type;
      _counts[key] = (_counts[key] ?? 0) + 1;
      _rememberHazard(detection, now);
    }

    // Silent ones were counted only: voice cooldown, another hazard has the
    // slot, a roadside one at low speed, or a weak box inside a crowd. The
    // camera boxes still show them.
    if (!_hazardAlerts || !detection.announce || life == LifeAlert.silent) {
      notifyListeners();
      return;
    }

    _enqueueAlert(DriveAlert.hazard(event));

    if (voiceEnabled && !_memoryJustWarned(detection.type, now)) {
      // Extra guard against bilingual double-spam from rapid events.
      unawaited(
        _tts.announceHazard(
          detection.type,
          _language,
          range: detection.range,
          etaSeconds: eta,
          count: detection.groupCount,
          roadside: event.roadside,
          urgent: event.urgent,
          crowd: event.crowd,
          unsureAnimal: event.unsureAnimal,
        ),
      );
    }
  }

  /// After a "Crowd ahead" warning, single people need
  /// [RoadZone.crowdSingleMinConfidence] to speak for this long (fewer false
  /// alarms in crowded areas).
  static const crowdHold = Duration(seconds: 10);
  DateTime? _crowdUntil;

  // ----------------------------------------------------- GPS hazard memory

  double? _lastLatitude;
  double? _lastLongitude;
  bool _hazardMemoryReady = false;

  /// When memory last warned about each road hazard type. The live alert for
  /// the same type right after keeps its card but not its voice, so one
  /// pothole is not announced twice.
  final Map<HazardType, DateTime> _memoryWarnedAt = {};
  static const memoryVoiceQuiet = Duration(seconds: 20);

  bool _memoryJustWarned(HazardType type, DateTime now) {
    final at = _memoryWarnedAt[type];
    return at != null && now.difference(at) < memoryVoiceQuiet;
  }

  Future<void> _startHazardMemory() async {
    try {
      await _hazardMap.load(DateTime.now());
      _hazardMap.startTrip();
      _hazardMemoryReady = true;
    } catch (e) {
      // Storage not open (tests / first launch error): drive without memory.
      debugPrint('Hazard memory off: $e');
      _hazardMemoryReady = false;
    }
  }

  /// Saves a confirmed road hazard at the car's GPS position.
  void _rememberHazard(HazardDetection detection, DateTime now) {
    final lat = _lastLatitude;
    final lng = _lastLongitude;
    if (!_hazardMemoryReady || !_usingGps || lat == null || lng == null) {
      return;
    }
    unawaited(
      _hazardMap.record(
        type: detection.type,
        confidence: detection.confidence,
        latitude: lat,
        longitude: lng,
        headingDegrees: _lastHeadingAccurate ? _lastHeadingDegrees : null,
        at: now,
      ),
    );
  }

  /// On each GPS sample: warn about a saved hazard ahead, and forget ones the
  /// camera passed without seeing again (repaired).
  void _checkHazardMemory(GpsSample sample) {
    if (!_hazardMemoryReady) return;
    final heading = _lastHeadingAccurate ? sample.headingDegrees : null;
    unawaited(
      _hazardMap.updatePasses(
        latitude: sample.latitude,
        longitude: sample.longitude,
        headingDegrees: heading,
        cameraOn: usingRealtimeModel,
        now: DateTime.now(),
      ),
    );
    final ahead = _hazardMap.nextWarning(
      latitude: sample.latitude,
      longitude: sample.longitude,
      headingDegrees: heading,
      speedKph: _speedKph,
    );
    if (ahead == null || !_hazardAlerts) return;

    final eta = (ahead.distanceMeters / (_speedKph / 3.6)).round().clamp(2, 30);
    final event = HazardEvent(
      type: ahead.hazard.type,
      at: DateTime.now(),
      confidence: 1,
      speedKph: _speedKph,
      distanceMeters: ahead.distanceMeters,
      etaSeconds: eta,
      fromMemory: true,
    );
    // Not counted in the trip log: the camera has not seen it on this trip.
    _memoryWarnedAt[ahead.hazard.type] = DateTime.now();
    _enqueueAlert(DriveAlert.hazard(event));
    if (voiceEnabled) {
      unawaited(
        _tts.announceHazard(
          ahead.hazard.type,
          _language,
          etaSeconds: eta,
        ),
      );
    }
    debugPrint(
      'Hazard memory: ${ahead.hazard.type.name} '
      '${ahead.distanceMeters.round()} m ahead (seen ${ahead.hazard.seenCount}x)',
    );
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

    _showSignCard(sign);
    _enqueueAlert(DriveAlert.sign(sign));
    notifyListeners();

    // One-class boards wait for OCR so the spoken limit matches the HUD.
    if (sign.sign == TrafficSign.genericSign) return;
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
    final english = reading.ocrEnglish;
    final urdu = reading.ocrUrdu;
    final spoken = english != null &&
        english.isNotEmpty &&
        english != 'Traffic sign ahead';

    if (reading.sign.isSpeedLimitCandidate ||
        reading.sign == TrafficSign.genericSign) {
      // M4: only an OCR-read number changes the limit, never the label.
      if (limit == null && reading.sign.isSpeedLimitCandidate) return;
      if (limit != null) _speedLimitKph = limit;
      _showSignCard(reading);
      _enqueueAlert(DriveAlert.sign(reading));
      notifyListeners();
      if (!_signMayTalk) return;
      if (spoken) {
        unawaited(
          _tts.announceSign(
            _language,
            english: english,
            urdu: (urdu == null || urdu.isEmpty) ? english : urdu,
          ),
        );
        return;
      }
      if (limit != null) {
        unawaited(_tts.announceSpeedLimit(_language, limitKph: limit));
      }
      return;
    }

    // Named classes: keep the card, speak OCR meaning when we have one.
    final visible = _visibleSign;
    if (visible == null || !visible.sameSightingAs(reading)) return;
    _visibleSign = reading;
    _lastSign = reading;
    _enqueueAlert(DriveAlert.sign(reading));
    notifyListeners();
    if (_signMayTalk && spoken) {
      unawaited(
        _tts.announceSign(
          _language,
          english: english,
          urdu: (urdu == null || urdu.isEmpty) ? english : urdu,
        ),
      );
    }
  }

  void _showSignCard(SignDetection sign) {
    _lastSign = sign;
    _visibleSign = sign;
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
    final lastOverspeed = _lastOverspeedVoiceAt;
    return lastOverspeed == null ||
        DateTime.now().difference(lastOverspeed) >= signAfterOverspeedGap;
  }

  @override
  void dispose() {
    _detectionSub?.cancel();
    _signSub?.cancel();
    _signReadingSub?.cancel();
    _signCardTimer?.cancel();
    final d = _detector;
    if (d is CameraYoloHazardDetector) {
      d.onFrameTap = null;
      d.onVehicles = null;
    }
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
