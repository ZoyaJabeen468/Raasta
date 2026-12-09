import 'package:flutter_test/flutter_test.dart';

import 'package:raasta/core/speed/overspeed_monitor.dart';
import 'package:raasta/core/speed/speed_config.dart';
import 'package:raasta/core/speed/speed_filter.dart';
import 'package:raasta/core/speed/speed_limit_tracker.dart';
import 'package:raasta/data/models/app_settings.dart';
import 'package:raasta/data/models/trip_record.dart';

final t0 = DateTime(2026, 12, 7, 10);
DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

/// Runs [speeds] (one per second) through a monitor and returns the updates
/// that did something, keyed by second.
Map<int, OverspeedUpdate> run(
  OverspeedMonitor m,
  List<double> speeds, {
  int limit = 60,
  bool Function(int second)? signalOk,
}) {
  final out = <int, OverspeedUpdate>{};
  for (var s = 0; s < speeds.length; s++) {
    final u = m.update(
      speedKph: speeds[s],
      limitKph: limit,
      limitFromSign: false,
      now: at(s),
      signalOk: signalOk?.call(s) ?? true,
    );
    if (u.started != null || u.ended != null || u.voice != OverspeedVoice.none) {
      out[s] = u;
    }
  }
  return out;
}

List<double> repeat(double v, int n) => List<double>.filled(n, v);

void main() {
  group('SpeedConfig', () {
    test('default limit follows the road type', () {
      const c = SpeedConfig();
      expect(c.copyWith(roadType: RoadType.city).defaultLimitKph, 60);
      expect(c.copyWith(roadType: RoadType.motorway).defaultLimitKph, 120);
      expect(
        c.copyWith(roadType: RoadType.custom, customLimitKph: 45)
            .defaultLimitKph,
        45,
      );
    });

    test('copyWith keeps tuning values', () {
      const c = SpeedConfig(enterAfter: Duration(seconds: 9));
      expect(c.copyWith(toleranceKph: 5).enterAfter, const Duration(seconds: 9));
    });

    test('AppSettings builds the drive config from Settings', () {
      const s = AppSettings(
        speedAlerts: false,
        roadType: RoadType.highway,
        speedToleranceKph: 5,
        speedDemoMode: true,
      );
      final c = s.speedConfig;
      expect(c.alertsEnabled, isFalse);
      expect(c.defaultLimitKph, 100);
      expect(c.toleranceKph, 5);
      expect(c.demoMode, isTrue);
    });

    test('RoadType.fromName falls back to city', () {
      expect(RoadType.fromName('motorway'), RoadType.motorway);
      expect(RoadType.fromName('nonsense'), RoadType.city);
      expect(RoadType.fromName(null), RoadType.city);
    });
  });

  group('OverspeedMonitor', () {
    test('GPS wobble around the limit is not an event', () {
      final m = OverspeedMonitor(const SpeedConfig());
      final wobble = <double>[59, 61, 62, 63, 61, 59, 62, 63, 60, 64, 59];
      final out = run(m, [...wobble, ...wobble, ...wobble]);
      expect(out, isEmpty);
      expect(m.isSpeeding, isFalse);
    });

    test('steady speeding is one event with its length and peak', () {
      final m = OverspeedMonitor(const SpeedConfig());
      final out = run(m, [...repeat(70, 10), ...repeat(55, 10)]);
      expect(out.keys, [3, 15]);
      expect(out[3]!.started, isNotNull);
      expect(out[3]!.voice, OverspeedVoice.warn);
      final ended = out[15]!.ended!;
      expect(ended.secondsAt(at(15)), 10);
      expect(ended.peakSpeedKph, 70);
      expect(m.totalSecondsAt(at(20)), 10);
    });

    test('a short dip under the limit does not split the event', () {
      final m = OverspeedMonitor(const SpeedConfig());
      final out = run(m, [
        ...repeat(70, 5),
        ...repeat(58, 3),
        ...repeat(70, 5),
        ...repeat(55, 6),
      ]);
      expect(out.values.where((u) => u.started != null), hasLength(1));
      expect(out.values.where((u) => u.ended != null), hasLength(1));
    });

    test('voice repeats only every repeatVoiceEvery while still over', () {
      final m = OverspeedMonitor(const SpeedConfig());
      final out = run(m, repeat(70, 100));
      expect(out.keys, [3, 48, 93]);
    });

    test('escalates to severe when far over the limit', () {
      final m = OverspeedMonitor(const SpeedConfig());
      final out = run(m, [...repeat(70, 15), ...repeat(85, 10)]);
      expect(out[3]!.voice, OverspeedVoice.warn);
      expect(out[15]!.voice, OverspeedVoice.severe);
    });

    test('tolerance comes from the config', () {
      expect(run(OverspeedMonitor(const SpeedConfig()), repeat(63, 10)), isEmpty);
      expect(
        run(OverspeedMonitor(const SpeedConfig()), repeat(64, 10)),
        isNotEmpty,
      );
      expect(
        run(
          OverspeedMonitor(const SpeedConfig(toleranceKph: 10)),
          repeat(68, 10),
        ),
        isEmpty,
      );
    });

    test('no alerts while the GPS signal is weak', () {
      final m = OverspeedMonitor(const SpeedConfig());
      expect(run(m, repeat(70, 10), signalOk: (_) => false), isEmpty);
    });

    test('finish closes an open episode', () {
      final m = OverspeedMonitor(const SpeedConfig());
      run(m, repeat(70, 8));
      final e = m.finish(at(8));
      expect(e, isNotNull);
      expect(m.isSpeeding, isFalse);
      expect(m.totalSecondsAt(at(8)), 8);
    });
  });

  group('SpeedFilter', () {
    SpeedFix fix(int s, double kph, {double? acc, double? speedAcc}) =>
        SpeedFix(
          at: at(s),
          latitude: 33.6844,
          longitude: 73.0479,
          speedKph: kph,
          horizontalAccuracyM: acc,
          speedAccuracyMps: speedAcc,
        );

    test('ignores fixes with poor accuracy', () {
      final f = SpeedFilter(const SpeedConfig());
      expect(f.add(fix(0, 50, acc: 80)), isNull);
      expect(f.speedKph, 0);
      expect(f.add(fix(1, 50, acc: 5)), 50);
    });

    test('a single spike is removed by the median', () {
      final f = SpeedFilter(const SpeedConfig());
      f.add(fix(0, 50));
      f.add(fix(1, 50));
      f.add(fix(2, 150));
      expect(f.speedKph, lessThan(55));
    });

    test('reports 0 when parked (GPS drift)', () {
      final f = SpeedFilter(const SpeedConfig());
      f.add(fix(0, 2));
      expect(f.speedKph, 0);
    });

    test('works out speed from positions when the phone has none', () {
      final f = SpeedFilter(const SpeedConfig());
      // 0.001° of latitude ≈ 111 m in 4 s ≈ 100 km/h.
      f.add(SpeedFix(at: t0, latitude: 33.0, longitude: 73.0));
      final v = f.add(
        SpeedFix(
          at: t0.add(const Duration(seconds: 4)),
          latitude: 33.001,
          longitude: 73.0,
        ),
      );
      expect(v, isNotNull);
      expect(v!, closeTo(100, 3));
    });

    test('untrusted reported speed falls back to positions', () {
      final f = SpeedFilter(const SpeedConfig());
      f.add(SpeedFix(at: t0, latitude: 33.0, longitude: 73.0));
      final v = f.add(
        SpeedFix(
          at: t0.add(const Duration(seconds: 4)),
          latitude: 33.001,
          longitude: 73.0,
          speedKph: 10,
          speedAccuracyMps: 9,
        ),
      );
      expect(v!, closeTo(100, 3));
    });

    test('goes stale without good fixes', () {
      final f = SpeedFilter(const SpeedConfig());
      expect(f.isStale(at(0)), isTrue);
      f.add(fix(0, 40));
      expect(f.isStale(at(2)), isFalse);
      expect(f.isStale(at(10)), isTrue);
    });

    test('distanceMeters (haversine)', () {
      final d = SpeedFilter.distanceMeters(33.0, 73.0, 33.001, 73.0);
      expect(d, closeTo(111.2, 0.5));
    });
  });

  group('SpeedLimitTracker', () {
    test('starts at the road-type default', () {
      final t = SpeedLimitTracker(
        const SpeedConfig().copyWith(roadType: RoadType.highway),
      );
      expect(t.limitKph, 100);
      expect(t.source, SpeedLimitSource.roadDefault);
    });

    test('a sign limit holds, then expires by distance', () {
      final t = SpeedLimitTracker(const SpeedConfig());
      t.setFromSign(40, odometerM: 1000, now: at(0));
      expect(t.limitKph, 40);
      expect(t.fromSign, isTrue);
      expect(t.update(odometerM: 3000, now: at(60)), isFalse);
      expect(t.update(odometerM: 4000, now: at(120)), isTrue);
      expect(t.limitKph, 60);
      expect(t.source, SpeedLimitSource.roadDefault);
    });

    test('a sign limit expires by time', () {
      final t = SpeedLimitTracker(const SpeedConfig());
      t.setFromSign(80, odometerM: 0, now: at(0));
      expect(t.update(odometerM: 100, now: at(599)), isFalse);
      expect(t.update(odometerM: 100, now: at(600)), isTrue);
    });

    test('changing the road type moves a default limit, not a sign one', () {
      final t = SpeedLimitTracker(const SpeedConfig());
      t.config = const SpeedConfig().copyWith(roadType: RoadType.arterial);
      expect(t.limitKph, 80);
      t.setFromSign(50, odometerM: 0, now: at(0));
      t.config = const SpeedConfig().copyWith(roadType: RoadType.motorway);
      expect(t.limitKph, 50);
    });
  });

  group('demoSpeedKph', () {
    test('goes under, over, far over, then back under the limit', () {
      const c = SpeedConfig();
      double v(int s) => demoSpeedKph(second: s, limitKph: 60, config: c);
      expect(v(5), lessThan(60));
      expect(v(20), greaterThan(63));
      expect(v(40), greaterThan(80));
      expect(v(60), lessThan(60));
    });

    test('a full demo loop triggers warn, severe and an end', () {
      const c = SpeedConfig();
      final m = OverspeedMonitor(c);
      final speeds = [
        for (var s = 1; s <= 70; s++)
          demoSpeedKph(second: s, limitKph: 60, config: c),
      ];
      final out = run(m, speeds);
      final voices = out.values.map((u) => u.voice).toList();
      expect(voices, contains(OverspeedVoice.warn));
      expect(voices, contains(OverspeedVoice.severe));
      expect(out.values.where((u) => u.ended != null), hasLength(1));
    });
  });

  group('SpeedWarning log', () {
    test('saves duration and peak; old warnings still load', () {
      const w = SpeedWarning(limitKph: 60, speedKph: 66, limitFromSign: true);
      final done = w.finished(durationSeconds: 12, peakSpeedKph: 78);
      final loaded = SpeedWarning.fromMap(done.toMap());
      expect(loaded.durationSeconds, 12);
      expect(loaded.peakSpeedKph, 78);
      expect(loaded.peakOverKph, 18);

      final old = SpeedWarning.fromMap({
        'limitKph': 60,
        'speedKph': 70,
        'limitFromSign': false,
      });
      expect(old.durationSeconds, 0);
      expect(old.peakSpeedKph, 70);
    });

    test('trip keeps time over the limit and worst overspeed', () {
      final trip = TripRecord(
        id: 't',
        startedAt: t0,
        durationSeconds: 600,
        distanceMeters: 5000,
        hazards: const {},
        secondsOverLimit: 42,
        speedWarnings: const [
          SpeedWarning(
            limitKph: 60,
            speedKph: 65,
            limitFromSign: false,
            peakSpeedKph: 72,
          ),
          SpeedWarning(
            limitKph: 40,
            speedKph: 50,
            limitFromSign: true,
            peakSpeedKph: 61,
          ),
        ],
      );
      final loaded = TripRecord.fromMap(trip.toMap());
      expect(loaded.secondsOverLimit, 42);
      expect(loaded.worstOverKph, 21);
    });
  });
}
