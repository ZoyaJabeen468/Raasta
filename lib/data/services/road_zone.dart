import '../models/hazard_type.dart';
import 'hazard_detector.dart';

/// Where a person or animal stands relative to the road (M5 FE-3).
enum Placement { onRoad, roadside }

/// What the driver should be told about one person / animal (M5 FE-4, FE-5).
enum LifeAlert {
  /// Counted and boxed, but not spoken (roadside at low speed, or a weak
  /// single-person box inside a crowd).
  silent,

  /// "Pedestrian by the roadside."
  roadside,

  /// "Slow down. Pedestrian ahead…" (far: "Pedestrian far ahead…")
  normal,

  /// "Watch out! Pedestrian close ahead…" — on the road and close.
  urgent,

  /// "Crowd ahead. Slow down."
  crowd,
}

/// Rough road area in the upright camera frame, and the alert rules for
/// people and animals (T4).
///
/// The road is a trapezoid: wide at the bottom of the frame, narrowing to the
/// horizon. It is an estimate from a centred, forward-facing phone, not lane
/// detection.
class RoadZone {
  const RoadZone._();

  /// Height of the horizon (0 = top, 1 = bottom of the frame).
  static const horizonY = 0.45;

  /// Half the road width at the bottom edge and at the horizon (0-1 of width).
  static const bottomHalfWidth = 0.45;
  static const horizonHalfWidth = 0.10;

  /// A box counts as on the road when this share of its width overlaps it.
  static const minOverlap = 0.40;

  /// "Close": near band, or this many seconds or less away.
  static const urgentEtaSeconds = 3;

  /// Roadside people / animals are not spoken below this speed.
  static const roadsideQuietBelowKph = 20.0;

  /// This many people seen in the last [CameraYoloHazardDetector.crowdWindow]
  /// is a crowd.
  static const crowdSize = 3;

  /// Inside a crowd, a single person is spoken only above this. The SRS asked
  /// for 80%, but at Pass 6 / 416 almost no person scores that high, so
  /// people in groups were never spoken (video test 3). Report item C8.
  static const crowdSingleMinConfidence = 0.60;

  /// Road half-width at height [y].
  static double halfWidthAt(double y) {
    if (y <= horizonY) return horizonHalfWidth;
    final t = ((y - horizonY) / (1 - horizonY)).clamp(0.0, 1.0);
    return horizonHalfWidth + (bottomHalfWidth - horizonHalfWidth) * t;
  }

  /// On road when the foot point is inside the road, or a wide box (a cow
  /// across the lane) overlaps it enough.
  static Placement placementOf(HazardDetection d) {
    if (!d.hasBox) return Placement.onRoad;
    final foot = d.bottom!;
    final half = halfWidthAt(foot);
    final roadL = 0.5 - half;
    final roadR = 0.5 + half;
    final cx = (d.left! + d.right!) / 2;
    if (cx >= roadL && cx <= roadR) return Placement.onRoad;
    final w = d.right! - d.left!;
    if (w <= 0) return Placement.roadside;
    final overlap = (d.right!.clamp(roadL, roadR) - d.left!.clamp(roadL, roadR));
    return overlap / w >= minOverlap ? Placement.onRoad : Placement.roadside;
  }

  /// Close enough to need an urgent warning.
  static bool isClose(HazardRange? range, int? etaSeconds) =>
      range == HazardRange.near ||
      (etaSeconds != null && etaSeconds <= urgentEtaSeconds);

  /// The alert for a person or animal. Road hazards never come here.
  static LifeAlert decide({
    required HazardType type,
    required Placement placement,
    required HazardRange? range,
    required int? etaSeconds,
    required double speedKph,
    required int groupCount,
    required double confidence,
    required bool crowdInView,
  }) {
    final person = type == HazardType.person;
    if (person && groupCount >= crowdSize) return LifeAlert.crowd;
    if (person && crowdInView && confidence < crowdSingleMinConfidence) {
      return LifeAlert.silent;
    }
    if (placement == Placement.roadside) {
      return speedKph < roadsideQuietBelowKph
          ? LifeAlert.silent
          : LifeAlert.roadside;
    }
    return isClose(range, etaSeconds) ? LifeAlert.urgent : LifeAlert.normal;
  }
}
