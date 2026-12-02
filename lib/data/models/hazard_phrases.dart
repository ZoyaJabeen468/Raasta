import '../services/hazard_detector.dart';
import 'hazard_type.dart';

/// Spoken and on-screen hazard sentences, in English and Urdu.
///
/// One place for the words, so the voice and the alert card always match.
/// - [count] above 1 gives the grouped form: "3 potholes ahead" (T1 / A6).
/// - People and animals (T4): [roadside] "Cow by the roadside.",
///   [urgent] "Watch out! …", [crowd] "Crowd ahead. Slow down."
class HazardPhrases {
  const HazardPhrases._();

  static String english(
    HazardType type, {
    HazardRange? range,
    int? etaSeconds,
    int count = 1,
    bool roadside = false,
    bool urgent = false,
    bool crowd = false,
    bool unsureAnimal = false,
  }) {
    final place = _placeEn(range, etaSeconds);
    final many = count > 1;
    if (type.isLifeHazard) {
      if (crowd && type == HazardType.person) return 'Crowd ahead. Slow down.';
      final noun = _lifeNounEn(type, count, generic: unsureAnimal);
      if (roadside) return '$noun by the roadside.';
      // Far away: just tell them; "slow down now" for a far pedestrian
      // contradicted itself (phone video test).
      final lead = urgent
          ? 'Watch out! '
          : range == HazardRange.far
              ? ''
              : 'Slow down. ';
      return type == HazardType.person
          ? '$lead$noun $place.'
          : '$lead$noun on the road $place.';
    }
    switch (type) {
      case HazardType.speedBump:
        return 'Slow down. ${many ? '$count speed bumps' : 'Speed bump'} $place.';
      case HazardType.pothole:
        return '${many ? '$count potholes' : 'Pothole'} $place.';
      case HazardType.crack:
        return 'Cracked road.';
      case HazardType.roadSign:
        return 'Road sign $place.';
      case HazardType.wrongWay:
        return 'Warning. You appear to be driving the wrong way. Turn around safely.';
      default:
        return '${type.label} $place.';
    }
  }

  static String urdu(
    HazardType type, {
    HazardRange? range,
    int? etaSeconds,
    int count = 1,
    bool roadside = false,
    bool urgent = false,
    bool crowd = false,
    bool unsureAnimal = false,
  }) {
    final place = _placeUr(range, etaSeconds);
    final many = count > 1;
    if (type.isLifeHazard) {
      if (crowd && type == HazardType.person) {
        return 'آگے ہجوم ہے۔ رفتار کم کریں۔';
      }
      final noun = _lifeNounUr(type, count, generic: unsureAnimal);
      final verb = many ? 'ہیں' : 'ہے';
      if (roadside) return 'سڑک کے کنارے $noun $verb۔';
      final lead = urgent
          ? 'خبردار! '
          : range == HazardRange.far
              ? ''
              : 'رفتار کم کریں۔ ';
      return '$lead$place $noun $verb۔';
    }
    switch (type) {
      case HazardType.speedBump:
        return many
            ? 'رفتار کم کریں۔ $place $count سپیڈ بریکر ہیں۔'
            : 'رفتار کم کریں۔ $place سپیڈ بریکر ہے۔';
      case HazardType.pothole:
        return many ? '$place $count گڑھے ہیں۔' : '$place گڑھا ہے۔';
      case HazardType.crack:
        return 'ٹوٹی سڑک ہے۔';
      case HazardType.roadSign:
        return '$place سڑک کا نشان ہے۔';
      case HazardType.wrongWay:
        return 'خبردار۔ آپ غلط سمت میں جا رہے ہیں۔ محفوظ طریقے سے مڑیں۔';
      default:
        return '$place ${type.label}';
    }
  }

  /// "Pedestrian" / "2 pedestrians", "Cow" / "2 cows"…
  static String _lifeNounEn(HazardType type, int count, {bool generic = false}) {
    // A3: kind unsure (goat read as horse / dog), so do not guess.
    if (generic) return count > 1 ? '$count animals' : 'Animal';
    final (one, plural) = switch (type) {
      HazardType.person => ('Pedestrian', 'pedestrians'),
      HazardType.cow => ('Cow', 'cows'),
      HazardType.buffalo => ('Buffalo', 'buffaloes'),
      HazardType.dog => ('Dog', 'dogs'),
      HazardType.horse => ('Horse', 'horses'),
      HazardType.donkey => ('Donkey', 'donkeys'),
      HazardType.goat => ('Goat', 'goats'),
      _ => ('Animal', 'animals'),
    };
    return count > 1 ? '$count $plural' : one;
  }

  static String _lifeNounUr(HazardType type, int count, {bool generic = false}) {
    if (generic) return count > 1 ? '$count جانور' : 'جانور';
    final (one, plural) = switch (type) {
      HazardType.person => ('شخص', 'لوگ'),
      HazardType.cow => ('گائے', 'گائیں'),
      HazardType.buffalo => ('بھینس', 'بھینسیں'),
      HazardType.dog => ('کتا', 'کتے'),
      HazardType.horse => ('گھوڑا', 'گھوڑے'),
      HazardType.donkey => ('گدھا', 'گدھے'),
      HazardType.goat => ('بکری', 'بکریاں'),
      _ => ('جانور', 'جانور'),
    };
    return count > 1 ? '$count $plural' : one;
  }

  static String _placeEn(HazardRange? range, int? etaSeconds) {
    final band = range?.english ?? 'ahead';
    if (etaSeconds == null) return band;
    return '$band, about $etaSeconds seconds';
  }

  static String _placeUr(HazardRange? range, int? etaSeconds) {
    final band = range?.urdu ?? 'آگے';
    if (etaSeconds == null) return band;
    return '$band، تقریباً $etaSeconds سیکنڈ';
  }
}
