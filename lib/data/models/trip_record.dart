import 'hazard_type.dart';

/// One overspeed event (M4): the limit in force and the speed reached.
class SpeedWarning {
  const SpeedWarning({
    required this.limitKph,
    required this.speedKph,
    required this.limitFromSign,
  });

  final int limitKph;
  final double speedKph;

  /// True when the limit was read from a road sign (M3), false when it was
  /// the default limit.
  final bool limitFromSign;

  Map<String, dynamic> toMap() => {
    'limitKph': limitKph,
    'speedKph': speedKph,
    'limitFromSign': limitFromSign,
  };

  static SpeedWarning fromMap(Map<dynamic, dynamic> map) => SpeedWarning(
    limitKph: (map['limitKph'] as num?)?.toInt() ?? 0,
    speedKph: (map['speedKph'] as num?)?.toDouble() ?? 0,
    limitFromSign: map['limitFromSign'] as bool? ?? false,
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
    this.signs = const {},
    this.speedLimitsRead = 0,
    this.speedWarnings = const [],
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

  /// M3: road signs shown to the driver, keyed by sign title
  /// ("Stop", "School ahead"). Older trips have none.
  final Map<String, int> signs;

  /// M3/M4: speed limits read from signs by OCR during the trip.
  final int speedLimitsRead;

  /// M4: each overspeed event with the limit used and the speed reached.
  final List<SpeedWarning> speedWarnings;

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

  /// 0–100. Starts at 100 and drops with hazards encountered per kilometre
  /// plus a penalty for speeding. Very short trips are scored on raw hazard
  /// count so one pothole in the first 50 metres doesn't zero the score.
  int get safetyScore {
    final perKm = distanceKm < 0.5
        ? hazardCount * 2
        : hazardCount / distanceKm;
    final score = 100 - (perKm * 8).round() - (overspeedCount * 4);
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
      'hazards': hazards.map((k, v) => MapEntry(k.name, v)),
      'signs': signs,
      'speedLimitsRead': speedLimitsRead,
      'speedWarnings': [for (final w in speedWarnings) w.toMap()],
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
    return TripRecord(
      id: map['id'] as String? ?? '',
      startedAt:
          DateTime.tryParse(map['startedAt'] as String? ?? '') ??
          DateTime.now(),
      durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
      distanceMeters: (map['distanceMeters'] as num?)?.toDouble() ?? 0,
      maxSpeedKph: (map['maxSpeedKph'] as num?)?.toDouble() ?? 0,
      overspeedCount: (map['overspeedCount'] as num?)?.toInt() ?? 0,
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
    );
  }
}
