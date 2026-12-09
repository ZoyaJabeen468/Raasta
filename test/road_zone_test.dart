import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/hazard_event.dart';
import 'package:raasta/data/models/hazard_phrases.dart';
import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/services/hazard_detector.dart';
import 'package:raasta/data/services/road_zone.dart';
import 'package:raasta/presentation/screens/drive/models/drive_alert.dart';

HazardDetection box(
  double left,
  double top,
  double right,
  double bottom, {
  HazardType type = HazardType.person,
}) =>
    HazardDetection(
      type: type,
      confidence: 0.7,
      left: left,
      top: top,
      right: right,
      bottom: bottom,
    );

LifeAlert decide({
  HazardType type = HazardType.person,
  Placement placement = Placement.onRoad,
  HazardRange? range = HazardRange.mid,
  int? eta = 6,
  double speed = 40,
  int group = 1,
  double conf = 0.7,
  bool crowd = false,
}) =>
    RoadZone.decide(
      type: type,
      placement: placement,
      range: range,
      etaSeconds: eta,
      speedKph: speed,
      groupCount: group,
      confidence: conf,
      crowdInView: crowd,
    );

void main() {
  group('C4: on road or roadside', () {
    test('a person in the middle of the road is on the road', () {
      expect(RoadZone.placementOf(box(0.45, 0.5, 0.55, 0.8)), Placement.onRoad);
    });

    test('a person at the far left edge is roadside', () {
      expect(RoadZone.placementOf(box(0.0, 0.5, 0.06, 0.75)), Placement.roadside);
    });

    test('near the horizon the road is narrow', () {
      // x 0.3 is road at the bottom of the frame but roadside at the horizon.
      expect(RoadZone.placementOf(box(0.28, 0.85, 0.32, 0.98)), Placement.onRoad);
      expect(RoadZone.placementOf(box(0.28, 0.35, 0.32, 0.44)), Placement.roadside);
    });

    test('a wide cow across the lane edge counts as on the road', () {
      // Road at y 0.75 spans x 0.21-0.79. Centre 0.19 is outside, but 45%
      // of the box overlaps the road.
      expect(
        RoadZone.placementOf(box(0.0, 0.6, 0.38, 0.75, type: HazardType.cow)),
        Placement.onRoad,
      );
      // Only a sliver inside: roadside.
      expect(
        RoadZone.placementOf(box(0.0, 0.6, 0.25, 0.75, type: HazardType.cow)),
        Placement.roadside,
      );
    });
  });

  group('C5: closeness and speed', () {
    test('on road and near is urgent', () {
      expect(decide(range: HazardRange.near, eta: null), LifeAlert.urgent);
    });

    test('on road and 3 seconds away is urgent', () {
      expect(decide(range: HazardRange.far, eta: 3), LifeAlert.urgent);
    });

    test('on road and further away is normal', () {
      expect(decide(), LifeAlert.normal);
    });

    test('roadside is quiet in slow traffic and gentle when faster', () {
      expect(decide(placement: Placement.roadside, speed: 15), LifeAlert.silent);
      expect(decide(placement: Placement.roadside, speed: 45), LifeAlert.roadside);
    });
  });

  group('C7 + C8: crowds', () {
    test('three people in view is a crowd', () {
      expect(decide(group: 3), LifeAlert.crowd);
    });

    test('inside a crowd a weak single person stays quiet', () {
      // Gate lowered 0.80 -> 0.60 after video test 3 (report item C8).
      expect(decide(crowd: true, conf: 0.5), LifeAlert.silent);
    });

    test('inside a crowd a sure single person still speaks', () {
      expect(decide(crowd: true, conf: 0.85), LifeAlert.normal);
    });

    test('animals are never a crowd', () {
      expect(decide(type: HazardType.goat, group: 4), LifeAlert.normal);
    });
  });

  group('phrases', () {
    test('urgent', () {
      expect(
        HazardPhrases.english(HazardType.person,
            range: HazardRange.near, etaSeconds: 2, urgent: true),
        'Watch out! Pedestrian close ahead, about 2 seconds.',
      );
      expect(
        HazardPhrases.urdu(HazardType.cow, urgent: true),
        'خبردار! آگے گائے ہے۔',
      );
    });

    test('roadside', () {
      expect(HazardPhrases.english(HazardType.dog, roadside: true),
          'Dog by the roadside.');
      expect(HazardPhrases.urdu(HazardType.person, roadside: true),
          'سڑک کے کنارے شخص ہے۔');
    });

    test('crowd', () {
      expect(HazardPhrases.english(HazardType.person, count: 4, crowd: true),
          'Crowd ahead. Slow down.');
      expect(HazardPhrases.urdu(HazardType.person, crowd: true),
          'آگے ہجوم ہے۔ رفتار کم کریں۔');
    });

    test('normal person sentence is unchanged', () {
      expect(HazardPhrases.english(HazardType.person, etaSeconds: 4),
          'Slow down. Pedestrian ahead, about 4 seconds.');
    });
  });

  group('C10: card', () {
    HazardEvent event({bool urgent = false, bool crowd = false}) => HazardEvent(
          type: HazardType.person,
          at: DateTime(2026),
          confidence: 0.8,
          speedKph: 40,
          urgent: urgent,
          crowd: crowd,
        );

    test('an urgent person shows DANGER and comes first', () {
      final a = DriveAlert.hazard(event(urgent: true));
      expect(a.severityLabel, 'DANGER');
      expect(a.priority, greaterThan(DriveAlert.hazard(event()).priority));
    });

    test('a crowd shows CROWD', () {
      expect(DriveAlert.hazard(event(crowd: true)).severityLabel, 'CROWD');
    });
  });
}
