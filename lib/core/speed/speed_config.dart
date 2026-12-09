/// Road types the driver can pick in Settings, each with the usual legal
/// limit for cars on Pakistani roads (NHMP, as restored in June 2026).
/// Limits change from time to time, so the driver can also pick [custom]
/// and set their own.
enum RoadType {
  /// Residential and city streets.
  city('City', 60),

  /// Urban arterial roads (e.g. Islamabad Expressway, Murree Road).
  arterial('Arterial road', 80),

  /// National highways (e.g. G.T. Road / N-5).
  highway('Highway', 100),

  /// Motorways (M-1, M-2, …).
  motorway('Motorway', 120),

  /// Driver-set limit ([SpeedConfig.customLimitKph]).
  custom('Custom', 0);

  const RoadType(this.label, this.presetLimitKph);

  final String label;

  /// Preset limit in km/h (0 for [custom]).
  final int presetLimitKph;

  static RoadType fromName(String? name) => RoadType.values.firstWhere(
    (t) => t.name == name,
    orElse: () => RoadType.city,
  );
}

/// Every number M4 speed monitoring uses, in one place.
///
/// The fields a driver would change (alerts on/off, road type, custom
/// limit, tolerance, demo mode) come from Settings via [copyWith]; the
/// rest are tuning values with sensible defaults that tests and future
/// settings can override. Pure Dart, so it can be unit tested.
class SpeedConfig {
  const SpeedConfig({
    this.alertsEnabled = true,
    this.roadType = RoadType.city,
    this.customLimitKph = 60,
    this.toleranceKph = 3,
    this.demoMode = false,
    // GPS speed filter
    this.maxHorizontalAccuracyM = 25,
    this.maxSpeedAccuracyMps = 3,
    this.gpsStaleAfter = const Duration(seconds: 4),
    this.medianWindow = 3,
    this.smoothing = 0.45,
    this.stationaryBelowKph = 3,
    this.maxPlausibleKph = 200,
    this.minDerivedInterval = const Duration(milliseconds: 500),
    this.maxDerivedInterval = const Duration(seconds: 10),
    // Overspeed episodes and voice
    this.enterAfter = const Duration(seconds: 3),
    this.exitAfter = const Duration(seconds: 5),
    this.repeatVoiceEvery = const Duration(seconds: 45),
    this.severeOverKph = 20,
    this.severeEscalationGap = const Duration(seconds: 10),
    this.cautionRatio = 0.9,
    // Sign limits
    this.signLimitDistanceM = 3000,
    this.signLimitDuration = const Duration(minutes: 10),
    // Demo profile (offsets from the limit, km/h)
    this.demoUnderKph = 15,
    this.demoOverKph = 12,
    this.demoSevereOverKph = 24,
  });

  /// Settings → Speed alerts. Off: no overspeed banner or voice (speed and
  /// limit still show on the HUD, events are still logged).
  final bool alertsEnabled;

  /// Settings → Road type. Sets the limit used when no sign limit applies.
  final RoadType roadType;

  /// Settings → Custom limit (km/h), used when [roadType] is custom.
  final int customLimitKph;

  /// Settings → Tolerance: km/h above the limit before it counts as
  /// speeding (GPS speed is never exact).
  final int toleranceKph;

  /// Settings → Speed demo: simulated speed that goes over the limit, to
  /// show the alerts indoors (viva / demo video).
  final bool demoMode;

  /// GPS fixes less accurate than this (metres) are ignored.
  final double maxHorizontalAccuracyM;

  /// Reported speeds with an uncertainty above this (m/s) are not trusted;
  /// speed is then worked out from distance ÷ time instead.
  final double maxSpeedAccuracyMps;

  /// No good fix for this long → "GPS weak": no new speeding decisions.
  final Duration gpsStaleAfter;

  /// Readings in the median that removes single spikes.
  final int medianWindow;

  /// Weight of the newest reading in the running average (0–1).
  final double smoothing;

  /// Below this the car is treated as stopped (GPS drifts at rest).
  final double stationaryBelowKph;

  /// Readings above this are glitches and are ignored.
  final double maxPlausibleKph;

  /// Distance ÷ time is only used across this range of fix intervals.
  final Duration minDerivedInterval;
  final Duration maxDerivedInterval;

  /// Over limit + tolerance this long → a speeding episode starts.
  final Duration enterAfter;

  /// At or under the limit this long → the episode ends.
  final Duration exitAfter;

  /// While still speeding, repeat the voice warning this often.
  final Duration repeatVoiceEvery;

  /// This far over the limit (km/h) → the stronger "slow down now" warning.
  final int severeOverKph;

  /// Minimum gap before escalating from the first to the severe warning.
  final Duration severeEscalationGap;

  /// HUD turns yellow from this share of the limit.
  final double cautionRatio;

  /// A sign's limit expires after this many metres without a new sign…
  final double signLimitDistanceM;

  /// …or after this long, whichever comes first.
  final Duration signLimitDuration;

  /// Demo: cruise this far under the limit, then over by [demoOverKph],
  /// then by [demoSevereOverKph].
  final int demoUnderKph;
  final int demoOverKph;
  final int demoSevereOverKph;

  /// Limit used when no sign limit applies.
  int get defaultLimitKph =>
      roadType == RoadType.custom ? customLimitKph : roadType.presetLimitKph;

  SpeedConfig copyWith({
    bool? alertsEnabled,
    RoadType? roadType,
    int? customLimitKph,
    int? toleranceKph,
    bool? demoMode,
  }) {
    return SpeedConfig(
      alertsEnabled: alertsEnabled ?? this.alertsEnabled,
      roadType: roadType ?? this.roadType,
      customLimitKph: customLimitKph ?? this.customLimitKph,
      toleranceKph: toleranceKph ?? this.toleranceKph,
      demoMode: demoMode ?? this.demoMode,
      maxHorizontalAccuracyM: maxHorizontalAccuracyM,
      maxSpeedAccuracyMps: maxSpeedAccuracyMps,
      gpsStaleAfter: gpsStaleAfter,
      medianWindow: medianWindow,
      smoothing: smoothing,
      stationaryBelowKph: stationaryBelowKph,
      maxPlausibleKph: maxPlausibleKph,
      minDerivedInterval: minDerivedInterval,
      maxDerivedInterval: maxDerivedInterval,
      enterAfter: enterAfter,
      exitAfter: exitAfter,
      repeatVoiceEvery: repeatVoiceEvery,
      severeOverKph: severeOverKph,
      severeEscalationGap: severeEscalationGap,
      cautionRatio: cautionRatio,
      signLimitDistanceM: signLimitDistanceM,
      signLimitDuration: signLimitDuration,
      demoUnderKph: demoUnderKph,
      demoOverKph: demoOverKph,
      demoSevereOverKph: demoSevereOverKph,
    );
  }
}

/// Choices offered in Settings (km/h).
const speedToleranceChoices = <int>[0, 3, 5, 10];
const customLimitChoices = <int>[
  20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 130,
];
