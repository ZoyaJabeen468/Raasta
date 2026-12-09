/// Which side of another vehicle the camera sees (M6).
///
/// The Pass 6 model reports this directly (`vehicle_front` / `vehicle_rear`),
/// so direction comes from a single frame. Tracking motion between frames is
/// not reliable at the phone's current frame rate.
enum VehicleFacing {
  /// We see its front: it is coming toward us.
  front,

  /// We see its back: it is travelling our way.
  rear,
}

/// One vehicle box from a single inference. Coordinates are normalised to the
/// rotated (portrait) camera frame, 0–1.
class VehicleObservation {
  const VehicleObservation({
    required this.facing,
    required this.confidence,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.open = false,
  });

  /// Two- or three-wheeler (motorbike, bicycle, rickshaw): its rider or driver
  /// is visible and must not be announced as a pedestrian.
  final bool open;

  final VehicleFacing facing;
  final double confidence;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;
  double get area => (right - left) * (bottom - top);
}

/// All vehicles seen in one inference, with the time the frame finished.
class VehicleFrame {
  const VehicleFrame({required this.at, required this.vehicles});

  final DateTime at;
  final List<VehicleObservation> vehicles;
}
