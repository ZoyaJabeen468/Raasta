import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/vehicle_observation.dart';
import 'package:raasta/data/services/traffic_flow_estimator.dart';

final t0 = DateTime(2026, 11, 27, 9);

VehicleObservation car(
  VehicleFacing facing,
  double cx, {
  double cy = 0.55,
  double size = 0.12,
  double conf = 0.8,
}) {
  return VehicleObservation(
    facing: facing,
    confidence: conf,
    left: cx - size / 2,
    top: cy - size / 2,
    right: cx + size / 2,
    bottom: cy + size / 2,
  );
}

VehicleFrame frame(int second, List<VehicleObservation> vehicles) =>
    VehicleFrame(at: t0.add(Duration(seconds: second)), vehicles: vehicles);

void main() {
  late TrafficFlowEstimator flow;
  setUp(() => flow = TrafficFlowEstimator());

  TrafficFlow read(int second) =>
      flow.read(t0.add(Duration(seconds: second))).flow;

  test('no vehicles is unknown', () {
    expect(read(0), TrafficFlow.unknown);
  });

  test('normal two-way road: rears ahead, fronts on the right', () {
    flow.add(frame(0, [
      car(VehicleFacing.rear, 0.45),
      car(VehicleFacing.front, 0.80),
    ]));
    flow.add(frame(2, [car(VehicleFacing.front, 0.85, cy: 0.3)]));
    final r = flow.read(t0.add(const Duration(seconds: 2)));
    expect(r.flow, TrafficFlow.withUs);
    expect(r.againstVehicles, 0);
  });

  test('oncoming traffic only on the right is ignored, not wrong-way', () {
    flow.add(frame(0, [car(VehicleFacing.front, 0.78)]));
    flow.add(frame(3, [car(VehicleFacing.front, 0.82, cy: 0.25)]));
    flow.add(frame(6, [car(VehicleFacing.front, 0.90, cy: 0.8)]));
    expect(read(6), TrafficFlow.unknown);
  });

  test('two distinct vehicles facing us in our path is against the flow', () {
    flow.add(frame(0, [car(VehicleFacing.front, 0.40)]));
    flow.add(frame(4, [car(VehicleFacing.front, 0.20, cy: 0.3)]));
    final r = flow.read(t0.add(const Duration(seconds: 4)));
    expect(r.againstVehicles, 2);
    expect(r.flow, TrafficFlow.againstUs);
  });

  test('one car seen in several frames counts once', () {
    for (var s = 0; s < 4; s++) {
      flow.add(frame(s, [car(VehicleFacing.front, 0.40 + s * 0.03)]));
    }
    final r = flow.read(t0.add(const Duration(seconds: 3)));
    expect(r.againstVehicles, 1);
    expect(r.flow, TrafficFlow.unknown);
  });

  test('mixed evidence below the 75% share stays unknown', () {
    flow.add(frame(0, [
      car(VehicleFacing.front, 0.30),
      car(VehicleFacing.front, 0.50, cy: 0.2),
      car(VehicleFacing.rear, 0.40, cy: 0.85),
    ]));
    // 2 against, 1 with: share 0.67.
    expect(read(0), TrafficFlow.unknown);
  });

  test('weak or tiny boxes are ignored', () {
    flow.add(frame(0, [
      car(VehicleFacing.front, 0.30, conf: 0.3),
      car(VehicleFacing.front, 0.50, size: 0.03),
    ]));
    expect(flow.read(t0).againstVehicles, 0);
  });

  test('evidence older than the window is forgotten', () {
    flow.add(frame(0, [
      car(VehicleFacing.front, 0.30),
      car(VehicleFacing.front, 0.50, cy: 0.2),
    ]));
    expect(read(0), TrafficFlow.againstUs);
    expect(read(11), TrafficFlow.unknown);
  });

  test('reset clears all sightings', () {
    flow.add(frame(0, [car(VehicleFacing.rear, 0.4)]));
    flow.reset();
    expect(read(0), TrafficFlow.unknown);
  });
}
