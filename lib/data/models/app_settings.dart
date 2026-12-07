import '../../core/speed/speed_config.dart';
import 'language_preference.dart';

/// User-controlled app preferences shown on the settings screen.
class AppSettings {
  const AppSettings({
    this.darkMode = false,
    this.voiceAlerts = true,
    this.hazardAlerts = true,
    this.language = LanguagePreference.english,
    this.wrongWayDemoMode = false,
    this.speedAlerts = true,
    this.roadType = RoadType.city,
    this.customSpeedLimitKph = 60,
    this.speedToleranceKph = 3,
    this.speedDemoMode = false,
  });

  final bool darkMode;
  final bool voiceAlerts;
  final bool hazardAlerts;
  final LanguagePreference language;

  /// M6 FYP demo: treat the trip as wrong-way so the delayed alert can fire
  /// indoors without reversing on a real road.
  final bool wrongWayDemoMode;

  /// M4: overspeed banner and voice on/off.
  final bool speedAlerts;

  /// M4: road type whose usual limit applies when no sign limit is in force.
  final RoadType roadType;

  /// M4: limit (km/h) when [roadType] is [RoadType.custom].
  final int customSpeedLimitKph;

  /// M4: km/h over the limit before it counts as speeding.
  final int speedToleranceKph;

  /// M4 FYP demo: simulated speed that goes over the limit, indoors.
  final bool speedDemoMode;

  /// Speed-monitoring settings for the drive ([SpeedConfig] holds the
  /// tuning defaults).
  SpeedConfig get speedConfig => const SpeedConfig().copyWith(
    alertsEnabled: speedAlerts,
    roadType: roadType,
    customLimitKph: customSpeedLimitKph,
    toleranceKph: speedToleranceKph,
    demoMode: speedDemoMode,
  );

  static const defaults = AppSettings();

  AppSettings copyWith({
    bool? darkMode,
    bool? voiceAlerts,
    bool? hazardAlerts,
    LanguagePreference? language,
    bool? wrongWayDemoMode,
    bool? speedAlerts,
    RoadType? roadType,
    int? customSpeedLimitKph,
    int? speedToleranceKph,
    bool? speedDemoMode,
  }) {
    return AppSettings(
      darkMode: darkMode ?? this.darkMode,
      voiceAlerts: voiceAlerts ?? this.voiceAlerts,
      hazardAlerts: hazardAlerts ?? this.hazardAlerts,
      language: language ?? this.language,
      wrongWayDemoMode: wrongWayDemoMode ?? this.wrongWayDemoMode,
      speedAlerts: speedAlerts ?? this.speedAlerts,
      roadType: roadType ?? this.roadType,
      customSpeedLimitKph: customSpeedLimitKph ?? this.customSpeedLimitKph,
      speedToleranceKph: speedToleranceKph ?? this.speedToleranceKph,
      speedDemoMode: speedDemoMode ?? this.speedDemoMode,
    );
  }
}
