import 'language_preference.dart';

/// User-controlled app preferences shown on the settings screen.
class AppSettings {
  const AppSettings({
    this.darkMode = false,
    this.voiceAlerts = true,
    this.hazardAlerts = true,
    this.language = LanguagePreference.english,
    this.wrongWayDemoMode = false,
    this.wrongWayVideoTest = false,
    this.signDetection = false,
  });

  final bool darkMode;
  final bool voiceAlerts;
  final bool hazardAlerts;
  final LanguagePreference language;

  /// M6 FYP demo: treat the trip as wrong-way so the delayed alert can fire
  /// indoors without reversing on a real road.
  final bool wrongWayDemoMode;

  /// M6 video test: the real camera traffic-flow check runs on simulated
  /// speed, so a wrong-side driving video on a screen can trigger it. Not
  /// saved to trips.
  final bool wrongWayVideoTest;

  /// M3: run the traffic-sign model and OCR during a drive. Off by default
  /// while the sign model still raises false "Traffic sign" cards.
  final bool signDetection;

  static const defaults = AppSettings();

  AppSettings copyWith({
    bool? darkMode,
    bool? voiceAlerts,
    bool? hazardAlerts,
    LanguagePreference? language,
    bool? wrongWayDemoMode,
    bool? wrongWayVideoTest,
    bool? signDetection,
  }) {
    return AppSettings(
      darkMode: darkMode ?? this.darkMode,
      voiceAlerts: voiceAlerts ?? this.voiceAlerts,
      hazardAlerts: hazardAlerts ?? this.hazardAlerts,
      language: language ?? this.language,
      wrongWayDemoMode: wrongWayDemoMode ?? this.wrongWayDemoMode,
      wrongWayVideoTest: wrongWayVideoTest ?? this.wrongWayVideoTest,
      signDetection: signDetection ?? this.signDetection,
    );
  }
}
