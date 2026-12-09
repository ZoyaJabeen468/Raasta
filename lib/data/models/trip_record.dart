import 'hazard_type.dart';

/// One overspeed event (M4): the limit in force and the speed reached.
class SpeedWarning {
  const SpeedWarning({
    required this.limitKph,
    required this.speedKph,
    required this.limitFromSign,
    this.durationSeconds = 0,
    double? peakSpeedKph,
  }) : peakSpeedKph = peakSpeedKph ?? speedKph;

  final int limitKph;

  /// Speed when the episode started.
  final double speedKph;

  /// How long the driver stayed over the limit (0 for older trips).
  final int durationSeconds;

  /// Highest speed during the episode.
  final double peakSpeedKph;

  /// Highest km/h above the limit.
  double get peakOverKph => peakSpeedKph - limitKph;

  SpeedWarning finished({
    required int durationSeconds,
    required double peakSpeedKph,
  }) => SpeedWarning(
    limitKph: limitKph,
    speedKph: speedKph,
    limitFromSign: limitFromSign,
    durationSeconds: durationSeconds,
    peakSpeedKph: peakSpeedKph,
  );

  /// True when the limit was read from a road sign (M3), false when it was
  /// the default limit.
  final bool limitFromSign;

  Map<String, dynamic> toMap() => {
    'limitKph': limitKph,
    'speedKph': speedKph,
    'limitFromSign': limitFromSign,
    'durationSeconds': durationSeconds,
    'peakSpeedKph': peakSpeedKph,
  };

  static SpeedWarning fromMap(Map<dynamic, dynamic> map) => SpeedWarning(
    limitKph: (map['limitKph'] as num?)?.toInt() ?? 0,
    speedKph: (map['speedKph'] as num?)?.toDouble() ?? 0,
    limitFromSign: map['limitFromSign'] as bool? ?? false,
    durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
    peakSpeedKph: (map['peakSpeedKph'] as num?)?.toDouble(),
  );
}

/// One completed drive, stored locally after the trip ends.
class TripRecord {
  const TripRecord({
    required this.id,
    required this.startedAt,
    required this.durationSeconds,
    required this.distanceMeters,
    required this.hazards,
    this.maxSpeedKph = 0,
    this.overspeedCount = 0,
    this.overspeedSeconds = 0,
    this.signs = const {},
    this.speedLimitsRead = 0,
    this.speedWarnings = const [],
    this.secondsOverLimit = 0,
  });

  final String id;
  final DateTime startedAt;
  final int durationSeconds;
  final double distanceMeters;

  /// Hazard counts keyed by type; absent types mean zero detections.
  final Map<HazardType, int> hazards;

  final double maxSpeedKph;

  /// Times the driver crossed the speed limit during the trip.
  final int overspeedCount;

  /// Seconds spent above the speed limit (0 for trips saved before this).
  final int overspeedSeconds;

  /// M6 wrong-way warnings confirmed during the trip.
  int get wrongWayCount => hazards[HazardType.wrongWay] ?? 0;

  /// M3: road signs shown to the driver, keyed by sign title
  /// ("Stop", "School ahead"). Older trips have none.
  final Map<String, int> signs;

  /// M3/M4: speed limits read from signs by OCR during the trip.
  final int speedLimitsRead;

  /// M4: each overspeed event with the limit used and the speed reached.
  final List<SpeedWarning> speedWarnings;

  /// M4: total seconds spent over the limit (0 for older trips).
  final int secondsOverLimit;

  /// M4: worst overspeed of the trip (km/h above the limit), or 0.
  double get worstOverKph => speedWarnings.fold(
    0.0,
    (worst, w) => w.peakOverKph > worst ? w.peakOverKph : worst,
  );

  int get signCount => signs.values.fold(0, (sum, n) => sum + n);

  /// Overspeed events where the limit came from a road sign.
  int get signLimitWarnings =>
      speedWarnings.where((w) => w.limitFromSign).length;

  int get hazardCount => hazards.values.fold(0, (sum, n) => sum + n);

  double get distanceKm => distanceMeters / 1000;

  double get avgSpeedKph {
    if (durationSeconds <= 0) return 0;
    return distanceKm / (durationSeconds / 3600);
  }

  /// Score lost per speed-limit crossing.
  static const overspeedPenalty = 5;

  /// Most a trip can lose for time over the limit (whole trip over it).
  static const overspeedTimePenalty = 40;

  /// Score lost per confirmed wrong-way warning.
  static const wrongWayPenalty = 15;

  /// 0–100, based on how we drove: speeding and wrong-way driving.
  /// Road hazards (potholes, people, animals) are not the driver's fault, so
  /// they are shown on the summary but do not lower the score.
  int get safetyScore {
    final share = durationSeconds <= 0
        ? 0.0
        : (overspeedSeconds / durationSeconds).clamp(0.0, 1.0);
    final score =
        100 -
        overspeedCount * overspeedPenalty -
        (share * overspeedTimePenalty).round() -
        wrongWayCount * wrongWayPenalty;
    return score.clamp(0, 100);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'startedAt': startedAt.toIso8601String(),
      'durationSeconds': durationSeconds,
      'distanceMeters': distanceMeters,
      'maxSpeedKph': maxSpeedKph,
      'overspeedCount': overspeedCount,
      'overspeedSeconds': overspeedSeconds,
      'hazards': hazards.map((k, v) => MapEntry(k.name, v)),
      'signs': signs,
      'speedLimitsRead': speedLimitsRead,
      'speedWarnings': [for (final w in speedWarnings) w.toMap()],
      'secondsOverLimit': secondsOverLimit,
    };
  }

  static TripRecord fromMap(Map<dynamic, dynamic> map) {
    final raw = Map<dynamic, dynamic>.from(
      (map['hazards'] as Map?) ?? const {},
    );
    final rawSigns = Map<dynamic, dynamic>.from(
      (map['signs'] as Map?) ?? const {},
    );
    final rawWarnings = (map['speedWarnings'] as List?) ?? const [];
    final overspeed = (map['overspeedSeconds'] as num?)?.toInt() ?? 0;
    final overLimit = (map['secondsOverLimit'] as num?)?.toInt() ?? 0;
    final timeOverLimit = overspeed > overLimit ? overspeed : overLimit;
    return TripRecord(
      id: map['id'] as String? ?? '',
      startedAt:
          DateTime.tryParse(map['startedAt'] as String? ?? '') ??
          DateTime.now(),
      durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
      distanceMeters: (map['distanceMeters'] as num?)?.toDouble() ?? 0,
      maxSpeedKph: (map['maxSpeedKph'] as num?)?.toDouble() ?? 0,
      overspeedCount: (map['overspeedCount'] as num?)?.toInt() ?? 0,
      // Trips saved before the M3/M4 merge have only one of the two
      // time-over-limit fields (Zoya's `overspeedSeconds` or Amna's
      // `secondsOverLimit`). Both hold the same value, so each falls back
      // to the other (the larger one wins; they are equal when both exist).
      overspeedSeconds: timeOverLimit,
      hazards: {
        for (final entry in raw.entries)
          HazardType.fromName(entry.key as String?):
              (entry.value as num?)?.toInt() ?? 0,
      },
      signs: {
        for (final entry in rawSigns.entries)
          if (entry.key is String)
            entry.key as String: (entry.value as num?)?.toInt() ?? 0,
      },
      speedLimitsRead: (map['speedLimitsRead'] as num?)?.toInt() ?? 0,
      speedWarnings: [
        for (final w in rawWarnings)
          if (w is Map) SpeedWarning.fromMap(w),
      ],
      secondsOverLimit: timeOverLimit,
    );
  }
}
