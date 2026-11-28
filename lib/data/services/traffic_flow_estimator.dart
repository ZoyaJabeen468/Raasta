import 'dart:math' as math;

import '../models/vehicle_observation.dart';

/// What the camera says about the traffic around us (M6 FE-2).
enum TrafficFlow {
  /// Not enough vehicles seen recently to judge.
  unknown,

  /// Vehicles ahead are travelling our way: we are with the flow.
  withUs,

  /// Vehicles in our path are facing us: we are against the flow.
  againstUs,
}

/// Summary of the evidence window, for the HUD and for tests.
class TrafficFlowReading {
  const TrafficFlowReading({
    required this.flow,
    required this.againstVehicles,
    required this.withVehicles,
  });

  static const none = TrafficFlowReading(
    flow: TrafficFlow.unknown,
    againstVehicles: 0,
    withVehicles: 0,
  );

  final TrafficFlow flow;

  /// Distinct vehicles facing us inside our path.
  final int againstVehicles;

  /// Distinct vehicles travelling our way.
  final int withVehicles;
}

/// Works out the traffic flow direction from recent vehicle sightings.
///
/// Pakistan drives on the left, so on a normal two-way road oncoming cars
/// pass on the right of the frame. Those are ignored. A vehicle whose front
/// we see in the centre or left of the frame (our path) is evidence that we
/// are against the flow; any vehicle whose rear we see is evidence that we
/// are with it.
///
/// Sightings are grouped into distinct vehicles with a light position match,
/// so one car seen in five frames counts once.
class TrafficFlowEstimator {
  /// How far back sightings count.
  static const window = Duration(seconds: 10);

  /// Boxes centred right of this are the normal oncoming lane.
  static const pathMaxCenterX = 0.60;

  /// Smaller boxes are too far away to place in a lane.
  static const minArea = 0.002;

  /// Weaker boxes are ignored.
  static const minConfidence = 0.45;

  /// Distinct facing-us vehicles needed before calling it against the flow.
  static const minAgainstVehicles = 2;

  /// Share of the evidence that must be against us.
  static const againstShareNeeded = 0.75;

  /// Two sightings closer than this (normalised centre distance) and no more
  /// than [matchGap] apart are the same vehicle.
  static const matchCenterDist = 0.22;
  static const matchGap = Duration(seconds: 3);

  final List<_Track> _tracks = [];

  /// Adds one inference worth of vehicles.
  void add(VehicleFrame frame) {
    _prune(frame.at);
    for (final v in frame.vehicles) {
      final role = roleOf(v);
      if (role == null) continue;
      _match(v, role, frame.at);
    }
  }

  /// Current judgement over the last [window].
  TrafficFlowReading read(DateTime now) {
    _prune(now);
    var against = 0;
    var withUs = 0;
    for (final t in _tracks) {
      if (t.against) {
        against++;
      } else {
        withUs++;
      }
    }

    final total = against + withUs;
    var flow = TrafficFlow.unknown;
    if (against >= minAgainstVehicles &&
        against / total >= againstShareNeeded) {
      flow = TrafficFlow.againstUs;
    } else if (withUs >= 1 && withUs >= against) {
      flow = TrafficFlow.withUs;
    }
    return TrafficFlowReading(
      flow: flow,
      againstVehicles: against,
      withVehicles: withUs,
    );
  }

  /// Forget everything, e.g. after a turn onto a new road.
  void reset() => _tracks.clear();

  /// `true` = against evidence, `false` = with-flow evidence, `null` = ignored.
  static bool? roleOf(VehicleObservation v) {
    if (v.confidence < minConfidence || v.area < minArea) return null;
    if (v.facing == VehicleFacing.rear) return false;
    // A front on the right is ordinary oncoming traffic on a two-way road.
    return v.centerX <= pathMaxCenterX ? true : null;
  }

  void _match(VehicleObservation v, bool against, DateTime at) {
    _Track? best;
    var bestDist = matchCenterDist;
    for (final t in _tracks) {
      if (t.against != against) continue;
      if (at.difference(t.lastSeen) > matchGap) continue;
      final d = math.sqrt(
        math.pow(t.cx - v.centerX, 2) + math.pow(t.cy - v.centerY, 2),
      );
      if (d < bestDist) {
        bestDist = d;
        best = t;
      }
    }
    if (best != null) {
      best
        ..cx = v.centerX
        ..cy = v.centerY
        ..lastSeen = at;
      return;
    }
    _tracks.add(
      _Track(against: against, cx: v.centerX, cy: v.centerY, lastSeen: at),
    );
  }

  void _prune(DateTime now) {
    _tracks.removeWhere((t) => now.difference(t.lastSeen) > window);
  }
}

class _Track {
  _Track({
    required this.against,
    required this.cx,
    required this.cy,
    required this.lastSeen,
  });

  final bool against;
  double cx;
  double cy;
  DateTime lastSeen;
}
