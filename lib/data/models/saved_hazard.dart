import 'hazard_type.dart';

/// A road hazard the app saw before, kept on the phone with its GPS spot so
/// the next drive on the same road can warn 100–200 m early.
class SavedHazard {
  SavedHazard({
    required this.id,
    required this.type,
    required this.latitude,
    required this.longitude,
    required this.firstSeen,
    required this.lastSeen,
    this.headingDegrees,
    this.seenCount = 1,
    this.missCount = 0,
  });

  final String id;
  final HazardType type;
  final double latitude;
  final double longitude;

  /// Direction of travel when it was seen. Null when GPS had no heading.
  final double? headingDegrees;

  final DateTime firstSeen;
  DateTime lastSeen;

  /// Times the camera saw it (on any drive).
  int seenCount;

  /// Passes in a row where the camera was on but did not see it again.
  /// Two in a row means it was probably repaired, so it is removed.
  int missCount;

  Map<String, dynamic> toMap() => {
        'id': id,
        'type': type.name,
        'lat': latitude,
        'lng': longitude,
        'heading': headingDegrees,
        'firstSeen': firstSeen.toIso8601String(),
        'lastSeen': lastSeen.toIso8601String(),
        'seen': seenCount,
        'miss': missCount,
      };

  /// Null if the stored map is damaged or the type no longer exists.
  static SavedHazard? fromMap(Map<dynamic, dynamic> m) {
    HazardType? type;
    for (final t in HazardType.values) {
      if (t.name == m['type']) type = t;
    }
    final lat = (m['lat'] as num?)?.toDouble();
    final lng = (m['lng'] as num?)?.toDouble();
    final first = DateTime.tryParse(m['firstSeen'] as String? ?? '');
    final last = DateTime.tryParse(m['lastSeen'] as String? ?? '');
    final id = m['id'] as String?;
    if (type == null ||
        lat == null ||
        lng == null ||
        first == null ||
        last == null ||
        id == null) {
      return null;
    }
    return SavedHazard(
      id: id,
      type: type,
      latitude: lat,
      longitude: lng,
      headingDegrees: (m['heading'] as num?)?.toDouble(),
      firstSeen: first,
      lastSeen: last,
      seenCount: (m['seen'] as num?)?.toInt() ?? 1,
      missCount: (m['miss'] as num?)?.toInt() ?? 0,
    );
  }
}
