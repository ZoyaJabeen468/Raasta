import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/services/traffic_flow_estimator.dart';
import 'package:raasta/data/services/wrong_way_service.dart';

final t0 = DateTime(2026, 11, 27, 9);

/// Drives [WrongWayService] at 1 Hz and records what it asked for.
class Sim {
  Sim({bool demo = false}) {
    ww.demoForceConflict = demo;
  }

  final ww = WrongWayService();
  int second = 0;
  final confirmedAt = <int>[];
  final repeatAt = <int>[];
  final clearedAt = <int>[];
  final turnedAt = <int>[];

  void run(
    int seconds, {
    TrafficFlow flow = TrafficFlow.againstUs,
    double speed = 30,
    bool gps = true,
    double? heading = 90,
  }) {
    for (var i = 0; i < seconds; i++) {
      final u = ww.tick(
        now: t0.add(Duration(seconds: second)),
        speedKph: speed,
        speedReliable: gps,
        flow: flow,
        headingDegrees: heading,
        headingAccurate: heading != null,
      );
      if (u.confirmed) confirmedAt.add(second);
      if (u.repeatVoice) repeatAt.add(second);
      if (u.cleared) clearedAt.add(second);
      if (u.turned) turnedAt.add(second);
      second++;
    }
  }
}

void main() {
  test('FE-4: sustained against-flow confirms once at 60 s', () {
    final s = Sim()..run(75);
    expect(s.confirmedAt, [60]);
    expect(s.ww.isActive, isTrue);
  });

  test('progress seconds count up while confirming', () {
    final s = Sim()..run(31);
    expect(s.ww.conflictElapsedSeconds(t0), 30);
  });

  test('traffic going our way resets the timer', () {
    final s = Sim()
      ..run(50)
      ..run(1, flow: TrafficFlow.withUs)
      ..run(50);
    expect(s.confirmedAt, isEmpty);
  });

  test('a short gap with no vehicles pauses the timer instead of resetting',
      () {
    final s = Sim()
      ..run(40)
      ..run(10, flow: TrafficFlow.unknown)
      ..run(25);
    // 39 s counted before the gap, 21 more needed after it.
    expect(s.confirmedAt, [70]);
  });

  test('a gap longer than 15 s resets the timer', () {
    final s = Sim()
      ..run(40)
      ..run(20, flow: TrafficFlow.unknown)
      ..run(40);
    expect(s.confirmedAt, isEmpty);
  });

  test('U-turn: a large heading change resets, so no false alarm', () {
    final s = Sim()
      ..run(45, heading: 90)
      ..run(3, heading: 180)
      ..run(3, heading: 270)
      ..run(40, heading: 270);
    expect(s.turnedAt, isNotEmpty);
    expect(s.confirmedAt, isEmpty);
  });

  test('a lane change (small heading drift) does not reset', () {
    final s = Sim();
    for (var i = 0; i < 61; i++) {
      s.run(1, heading: 90 + (i.isEven ? 12 : -12));
    }
    expect(s.turnedAt, isEmpty);
    expect(s.confirmedAt, [60]);
  });

  test('time does not count while stopped or without real GPS', () {
    final stopped = Sim()..run(90, speed: 3);
    expect(stopped.confirmedAt, isEmpty);
    final noGps = Sim()..run(90, gps: false);
    expect(noGps.confirmedAt, isEmpty);
  });

  test('FE-5: voice repeats every 20 s, at most 3 times', () {
    final s = Sim()..run(160);
    expect(s.confirmedAt, [60]);
    expect(s.repeatAt, [80, 100, 120]);
  });

  test('acknowledging stops voice repeats but keeps the warning', () {
    final s = Sim()..run(61);
    s.ww.acknowledge();
    s.run(60);
    expect(s.repeatAt, isEmpty);
    expect(s.ww.isActive, isTrue);
  });

  test('warning clears when traffic is with us again', () {
    final s = Sim()
      ..run(65)
      ..run(1, flow: TrafficFlow.withUs);
    expect(s.clearedAt, [65]);
    expect(s.ww.isActive, isFalse);
  });

  test('warning clears after 30 s with no facing-us vehicles', () {
    final s = Sim()
      ..run(61)
      ..run(35, flow: TrafficFlow.unknown);
    expect(s.clearedAt, [91]);
  });

  test('cooldown: a second event needs 90 s after the first', () {
    final s = Sim()
      ..run(61)
      ..run(1, flow: TrafficFlow.withUs)
      ..run(120);
    // The second 60 s of conflict is complete at 121, but the cooldown holds
    // it until 150 (60 + 90).
    expect(s.confirmedAt, [60, 150]);
  });

  test('video test: simulated speed, no heading, cars facing us confirm',
      () {
    // Video test passes speedReliable = true on simulated speed; the phone
    // has no GPS heading at a desk.
    final s = Sim()..run(65, heading: null);
    expect(s.confirmedAt, [60]);
  });

  test('video test: a normal drive video never confirms', () {
    final s = Sim()
      ..run(40, flow: TrafficFlow.withUs, heading: null)
      ..run(30, flow: TrafficFlow.unknown, heading: null)
      ..run(40, flow: TrafficFlow.withUs, heading: null);
    expect(s.confirmedAt, isEmpty);
  });

  test('demo mode confirms after 20 s indoors, parked, no GPS', () {
    final s = Sim(demo: true)..run(25, speed: 0, gps: false, heading: null);
    expect(s.confirmedAt, [20]);
  });

  test('demo: acknowledging ends the warning', () {
    final s = Sim(demo: true)..run(21, speed: 0, gps: false);
    s.ww.acknowledge();
    expect(s.ww.isActive, isFalse);
  });

  test('countdown includes the cooldown instead of sitting at 0 s', () {
    final s = Sim(demo: true)..run(21, speed: 0, gps: false);
    s.ww.acknowledge();
    // Conflict keeps building; the next warning is held until 20 + 90 = 110.
    s.run(40, speed: 0, gps: false); // now at second 61
    final now = t0.add(const Duration(seconds: 60));
    expect(s.ww.secondsUntilAlert(now), 50);
    s.run(50, speed: 0, gps: false);
    expect(s.confirmedAt, [20, 110]);
  });

  test('countdown counts down the confirm window', () {
    final s = Sim()..run(11);
    expect(s.ww.secondsUntilAlert(t0.add(const Duration(seconds: 10))), 50);
  });

  test('headingDelta wraps around north', () {
    expect(WrongWayService.headingDelta(350, 10), 20);
    expect(WrongWayService.headingDelta(0, 180), 180);
  });
}
