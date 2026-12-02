import 'hazard_type.dart';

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
    final score = 100 -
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
    };
  }

  static TripRecord fromMap(Map<dynamic, dynamic> map) {
    final raw = Map<dynamic, dynamic>.from(
      (map['hazards'] as Map?) ?? const {},
    );
    return TripRecord(
      id: map['id'] as String? ?? '',
      startedAt:
          DateTime.tryParse(map['startedAt'] as String? ?? '') ??
          DateTime.now(),
      durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
      distanceMeters: (map['distanceMeters'] as num?)?.toDouble() ?? 0,
      maxSpeedKph: (map['maxSpeedKph'] as num?)?.toDouble() ?? 0,
      overspeedCount: (map['overspeedCount'] as num?)?.toInt() ?? 0,
      overspeedSeconds: (map['overspeedSeconds'] as num?)?.toInt() ?? 0,
      hazards: {
        for (final entry in raw.entries)
          HazardType.fromName(entry.key as String?):
              (entry.value as num?)?.toInt() ?? 0,
      },
    );
  }
}
