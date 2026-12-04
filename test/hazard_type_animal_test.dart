import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/hazard_type.dart';

void main() {
  test('trip "Animal" entry matches the unsure-animal alert', () {
    expect(HazardType.animal.label, 'Animal');
    expect(HazardType.animal.emoji, HazardType.unsureAnimalEmoji);
    expect(HazardType.animal.isLifeHazard, isTrue);
    // Never a YOLO class id.
    for (var id = 0; id <= 10; id++) {
      expect(HazardType.fromClassId(id), isNot(HazardType.animal));
    }
  });

  test('older trips keep their stored names', () {
    expect(HazardType.fromName('dog'), HazardType.dog);
    expect(HazardType.fromName('animal'), HazardType.animal);
  });
}
