import '../services/hazard_detector.dart';
import 'hazard_phrases.dart';
import 'hazard_type.dart';

/// A single hazard detection produced during a live drive.
class HazardEvent {
  const HazardEvent({
    required this.type,
    required this.at,
    required this.confidence,
    required this.speedKph,
    this.distanceMeters,
    this.range,
    this.etaSeconds,
    this.groupCount = 1,
    this.roadside = false,
    this.urgent = false,
    this.crowd = false,
    this.unsureAnimal = false,
    this.fromMemory = false,
  });

  /// Animal of unsure kind: worded as "Animal", not a guessed species.
  final bool unsureAnimal;

  /// A saved hazard from an earlier drive (GPS memory), not seen by the
  /// camera on this trip. The card says "SAVED HAZARD".
  final bool fromMemory;

  /// People / animals (T4): standing beside the road, not on it.
  final bool roadside;

  /// On the road and close: "Watch out!", red card.
  final bool urgent;

  /// Three or more people: "Crowd ahead".
  final bool crowd;

  final HazardType type;
  final DateTime at;

  /// Detector confidence, 0–1.
  final double confidence;

  /// Vehicle speed when the hazard was seen.
  final double speedKph;

  /// Ignored for live YOLO (do not treat as true range).
  final double? distanceMeters;

  final HazardRange? range;

  /// Rough time-to-hazard from GPS speed and [range]. Null when parked.
  final int? etaSeconds;

  /// How many hazards of this type were in view together.
  final int groupCount;

  /// Banner copy, same words as the voice. Bands only, never fake metres.
  String get bannerLine {
    if (type == HazardType.wrongWay) {
      return 'Wrong-way driving detected. Turn around safely.';
    }
    return HazardPhrases.english(
      type,
      range: range,
      etaSeconds: etaSeconds,
      count: groupCount,
      roadside: roadside,
      urgent: urgent,
      crowd: crowd,
      unsureAnimal: unsureAnimal,
    );
  }
}
