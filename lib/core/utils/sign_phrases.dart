import 'sign_text_parser.dart';

/// What kind of road sign a phrase belongs to. Drives the card colour/icon.
enum SignPhraseKind {
  /// Must obey (stop, no entry, no horn…).
  regulatory,

  /// Hazard ahead (slow, school, sharp turn…).
  warning,

  /// Information only (hospital, toll plaza, bus stop…).
  info,
}

/// One English road-sign phrase that M3 can read from text on a board.
///
/// Pure Dart (no Flutter) so matching can be unit tested without a device.
class SignPhrase {
  const SignPhrase({
    required this.id,
    required this.patterns,
    required this.title,
    required this.english,
    required this.urdu,
    required this.kind,
    this.speak = true,
    this.relatedSign,
  });

  /// Stable key, e.g. `school`.
  final String id;

  /// Accepted wordings, each a list of uppercase words.
  final List<List<String>> patterns;

  /// Short card title.
  final String title;

  /// Voice lines.
  final String english;
  final String urdu;

  final SignPhraseKind kind;

  /// False = card only, no voice (e.g. bus stop).
  final bool speak;

  /// `TrafficSign.classLabel` of the detector class with the same meaning.
  /// When the detector just announced that sign, the text is not repeated.
  final String? relatedSign;
}

/// A phrase found in OCR text.
class SignPhraseMatch {
  const SignPhraseMatch({
    required this.phrase,
    required this.edits,
    required this.coverage,
  });

  final SignPhrase phrase;

  /// Total letter corrections needed (0 = exact).
  final int edits;

  /// Share (0–1) of the text's letters that belong to the phrase. Low
  /// coverage means the phrase is part of a longer text, like a shop board.
  final double coverage;
}

/// Phrases seen on Pakistani roads (Islamabad/Rawalpindi signage, NHA
/// motorway boards). Longer wordings win over shorter ones, so
/// "NO U TURN" beats "U TURN" and "BUS STOP" beats "STOP".
const signPhrases = <SignPhrase>[
  SignPhrase(
    id: 'stop',
    patterns: [
      ['STOP'],
    ],
    title: 'Stop',
    english: 'Stop sign ahead',
    urdu: 'آگے رکنے کا نشان ہے۔',
    kind: SignPhraseKind.regulatory,
    relatedSign: 'stop',
  ),
  SignPhrase(
    id: 'slow',
    patterns: [
      ['SLOW'],
      ['DRIVE', 'SLOW'],
      ['GO', 'SLOW'],
      ['SLOW', 'DOWN'],
      ['DRIVE', 'SLOWLY'],
      ['REDUCE', 'SPEED'],
    ],
    title: 'Slow down',
    english: 'Slow down',
    urdu: 'رفتار آہستہ کریں۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'school',
    patterns: [
      ['SCHOOL'],
      ['SCHOOL', 'AHEAD'],
      ['SCHOOL', 'ZONE'],
      ['SCHOOL', 'CHILDREN'],
    ],
    title: 'School ahead',
    english: 'School ahead. Drive slowly.',
    urdu: 'آگے اسکول ہے۔ آہستہ چلائیں۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'hospital',
    patterns: [
      ['HOSPITAL'],
      ['HOSPITAL', 'AHEAD'],
    ],
    title: 'Hospital',
    english: 'Hospital ahead. Please do not use the horn.',
    urdu: 'آگے ہسپتال ہے۔ ہارن نہ بجائیں۔',
    kind: SignPhraseKind.info,
  ),
  SignPhrase(
    id: 'no_horn',
    patterns: [
      ['NO', 'HORN'],
      ['NO', 'HORNS'],
      ['HORN', 'PROHIBITED'],
      ['SILENCE', 'ZONE'],
      ['SILENT', 'ZONE'],
    ],
    title: 'No horn',
    english: 'No horn zone',
    urdu: 'یہاں ہارن بجانا منع ہے۔',
    kind: SignPhraseKind.regulatory,
  ),
  SignPhrase(
    id: 'one_way',
    patterns: [
      ['ONE', 'WAY'],
      ['ONEWAY'],
    ],
    title: 'One way',
    english: 'One way road',
    urdu: 'یہ یک طرفہ سڑک ہے۔',
    kind: SignPhraseKind.regulatory,
  ),
  SignPhrase(
    id: 'wrong_way',
    patterns: [
      ['WRONG', 'WAY'],
      ['GO', 'BACK'],
    ],
    title: 'Wrong way',
    english: 'Wrong way. Do not enter.',
    urdu: 'غلط سمت ہے۔ داخل نہ ہوں۔',
    kind: SignPhraseKind.regulatory,
  ),
  SignPhrase(
    id: 'no_entry',
    patterns: [
      ['NO', 'ENTRY'],
      ['DO', 'NOT', 'ENTER'],
      ['ENTRY', 'PROHIBITED'],
    ],
    title: 'No entry',
    english: 'No entry ahead',
    urdu: 'آگے داخلہ ممنوع ہے۔',
    kind: SignPhraseKind.regulatory,
    relatedSign: 'do_not_enter',
  ),
  SignPhrase(
    id: 'no_u_turn',
    patterns: [
      ['NO', 'U', 'TURN'],
      ['NO', 'UTURN'],
    ],
    title: 'No U-turn',
    english: 'No U-turn ahead',
    urdu: 'آگے یو ٹرن منع ہے۔',
    kind: SignPhraseKind.regulatory,
    relatedSign: 'do_not_u_turn',
  ),
  SignPhrase(
    id: 'u_turn',
    patterns: [
      ['U', 'TURN'],
      ['UTURN'],
    ],
    title: 'U-turn',
    english: 'U-turn ahead',
    urdu: 'آگے یو ٹرن ہے۔',
    kind: SignPhraseKind.info,
    speak: false,
    relatedSign: 'u_turn',
  ),
  SignPhrase(
    id: 'no_left_turn',
    patterns: [
      ['NO', 'LEFT', 'TURN'],
    ],
    title: 'No left turn',
    english: 'No left turn ahead',
    urdu: 'آگے بائیں مڑنا منع ہے۔',
    kind: SignPhraseKind.regulatory,
    relatedSign: 'do_not_turn_l',
  ),
  SignPhrase(
    id: 'no_right_turn',
    patterns: [
      ['NO', 'RIGHT', 'TURN'],
    ],
    title: 'No right turn',
    english: 'No right turn ahead',
    urdu: 'آگے دائیں مڑنا منع ہے۔',
    kind: SignPhraseKind.regulatory,
    relatedSign: 'do_not_turn_r',
  ),
  SignPhrase(
    id: 'no_overtaking',
    patterns: [
      ['NO', 'OVERTAKING'],
      ['DO', 'NOT', 'OVERTAKE'],
      ['OVERTAKING', 'PROHIBITED'],
    ],
    title: 'No overtaking',
    english: 'No overtaking',
    urdu: 'اوور ٹیک کرنا منع ہے۔',
    kind: SignPhraseKind.regulatory,
  ),
  SignPhrase(
    id: 'no_parking',
    patterns: [
      ['NO', 'PARKING'],
      ['PARKING', 'PROHIBITED'],
    ],
    title: 'No parking',
    english: 'No parking',
    urdu: 'یہاں پارکنگ منع ہے۔',
    kind: SignPhraseKind.regulatory,
    speak: false,
    relatedSign: 'no_parking',
  ),
  SignPhrase(
    id: 'no_stopping',
    patterns: [
      ['NO', 'STOPPING'],
      ['DO', 'NOT', 'STOP'],
    ],
    title: 'No stopping',
    english: 'No stopping',
    urdu: 'یہاں رکنا منع ہے۔',
    kind: SignPhraseKind.regulatory,
    speak: false,
    relatedSign: 'do_not_stop',
  ),
  SignPhrase(
    id: 'give_way',
    patterns: [
      ['GIVE', 'WAY'],
      ['YIELD'],
    ],
    title: 'Give way',
    english: 'Give way ahead',
    urdu: 'آگے راستہ دینے کا نشان ہے۔',
    kind: SignPhraseKind.regulatory,
    relatedSign: 'Give_way_warn',
  ),
  SignPhrase(
    id: 'keep_left',
    patterns: [
      ['KEEP', 'LEFT'],
    ],
    title: 'Keep left',
    english: 'Keep left',
    urdu: 'بائیں جانب رہیں۔',
    kind: SignPhraseKind.regulatory,
    speak: false,
    relatedSign: 'enter_left_lane',
  ),
  SignPhrase(
    id: 'keep_right',
    patterns: [
      ['KEEP', 'RIGHT'],
    ],
    title: 'Keep right',
    english: 'Keep right',
    urdu: 'دائیں جانب رہیں۔',
    kind: SignPhraseKind.regulatory,
    speak: false,
  ),
  SignPhrase(
    id: 'danger',
    patterns: [
      ['DANGER'],
      ['DANGER', 'AHEAD'],
      ['DANGEROUS'],
    ],
    title: 'Danger',
    english: 'Danger ahead. Drive carefully.',
    urdu: 'آگے خطرہ ہے۔ احتیاط سے چلائیں۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'sharp_turn',
    patterns: [
      ['SHARP', 'TURN'],
      ['SHARP', 'CURVE'],
      ['SHARP', 'BEND'],
      ['DANGEROUS', 'CURVE'],
      ['DANGEROUS', 'BEND'],
      ['BLIND', 'CURVE'],
      ['BLIND', 'TURN'],
    ],
    title: 'Sharp turn',
    english: 'Sharp turn ahead. Slow down.',
    urdu: 'آگے تیز موڑ ہے۔ رفتار کم کریں۔',
    kind: SignPhraseKind.warning,
    relatedSign: 'warning',
  ),
  SignPhrase(
    id: 'speed_breaker',
    patterns: [
      ['SPEED', 'BREAKER'],
      ['SPEED', 'BREAKERS'],
      ['SPEED', 'BUMP'],
      ['SPEED', 'HUMP'],
    ],
    title: 'Speed breaker',
    english: 'Speed breaker ahead',
    urdu: 'آگے اسپیڈ بریکر ہے۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'road_work',
    patterns: [
      ['ROAD', 'WORK'],
      ['ROAD', 'WORKS'],
      ['MEN', 'AT', 'WORK'],
      ['WORK', 'IN', 'PROGRESS'],
      ['ROAD', 'UNDER', 'CONSTRUCTION'],
    ],
    title: 'Road work',
    english: 'Road work ahead. Drive carefully.',
    urdu: 'آگے سڑک پر کام ہو رہا ہے۔ احتیاط کریں۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'road_closed',
    patterns: [
      ['ROAD', 'CLOSED'],
      ['ROAD', 'BLOCKED'],
    ],
    title: 'Road closed',
    english: 'Road closed ahead',
    urdu: 'آگے سڑک بند ہے۔',
    kind: SignPhraseKind.regulatory,
  ),
  SignPhrase(
    id: 'diversion',
    patterns: [
      ['DIVERSION'],
      ['DIVERSION', 'AHEAD'],
      ['DETOUR'],
    ],
    title: 'Diversion',
    english: 'Diversion ahead',
    urdu: 'آگے متبادل راستہ ہے۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'accident_zone',
    patterns: [
      ['ACCIDENT', 'PRONE', 'AREA'],
      ['ACCIDENT', 'PRONE'],
      ['ACCIDENT', 'ZONE'],
      ['ACCIDENT', 'AREA'],
    ],
    title: 'Accident zone',
    english: 'Accident prone area. Drive carefully.',
    urdu: 'یہ حادثات والا علاقہ ہے۔ احتیاط سے چلائیں۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'narrow_bridge',
    patterns: [
      ['NARROW', 'BRIDGE'],
      ['BRIDGE', 'AHEAD'],
    ],
    title: 'Narrow bridge',
    english: 'Narrow bridge ahead',
    urdu: 'آگے تنگ پل ہے۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'narrow_road',
    patterns: [
      ['NARROW', 'ROAD'],
      ['ROAD', 'NARROWS'],
      ['SINGLE', 'LANE'],
      ['SINGLE', 'LANE', 'TRAFFIC'],
      ['ONE', 'LANE', 'ROAD'],
      ['LANE', 'ENDS'],
    ],
    title: 'Narrow road',
    english: 'Road narrows ahead',
    urdu: 'آگے سڑک تنگ ہے۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'roundabout',
    patterns: [
      ['ROUNDABOUT'],
      ['ROUNDABOUT', 'AHEAD'],
    ],
    title: 'Roundabout',
    english: 'Roundabout ahead',
    urdu: 'آگے گول چکر ہے۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'pedestrian_crossing',
    patterns: [
      ['PEDESTRIAN', 'CROSSING'],
      ['ZEBRA', 'CROSSING'],
      ['PEDESTRIANS'],
      ['PEDESTRIAN'],
    ],
    title: 'Pedestrian crossing',
    english: 'Pedestrian crossing ahead',
    urdu: 'آگے پیدل گزرگاہ ہے۔',
    kind: SignPhraseKind.warning,
    relatedSign: 'ped_crossing',
  ),
  SignPhrase(
    id: 'railway_crossing',
    patterns: [
      ['RAILWAY', 'CROSSING'],
      ['LEVEL', 'CROSSING'],
      ['RAILWAY'],
    ],
    title: 'Railway crossing',
    english: 'Railway crossing ahead',
    urdu: 'آگے ریلوے پھاٹک ہے۔',
    kind: SignPhraseKind.warning,
    relatedSign: 'railway_crossing',
  ),
  SignPhrase(
    id: 'toll_plaza',
    patterns: [
      ['TOLL', 'PLAZA'],
      ['TOLL'],
    ],
    title: 'Toll plaza',
    english: 'Toll plaza ahead',
    urdu: 'آگے ٹول پلازہ ہے۔',
    kind: SignPhraseKind.info,
  ),
  SignPhrase(
    id: 'dead_end',
    patterns: [
      ['DEAD', 'END'],
      ['NO', 'THROUGH', 'ROAD'],
    ],
    title: 'Dead end',
    english: 'Dead end ahead',
    urdu: 'آگے راستہ بند ہے۔',
    kind: SignPhraseKind.info,
  ),
  SignPhrase(
    id: 'bus_stop',
    patterns: [
      ['BUS', 'STOP'],
    ],
    title: 'Bus stop',
    english: 'Bus stop',
    urdu: 'بس اسٹاپ',
    kind: SignPhraseKind.info,
    speak: false,
    relatedSign: 'bus_stop',
  ),
  SignPhrase(
    id: 'seat_belt',
    patterns: [
      ['SEAT', 'BELT'],
      ['FASTEN', 'SEAT', 'BELT'],
      ['WEAR', 'SEAT', 'BELT'],
    ],
    title: 'Seat belt',
    english: 'Please wear your seat belt',
    urdu: 'سیٹ بیلٹ باندھیں۔',
    kind: SignPhraseKind.info,
    speak: false,
  ),
  SignPhrase(
    id: 'lane_discipline',
    patterns: [
      ['LANE', 'DISCIPLINE'],
      ['KEEP', 'YOUR', 'LANE'],
      ['FOLLOW', 'LANE'],
    ],
    title: 'Lane discipline',
    english: 'Keep your lane',
    urdu: 'اپنی لین میں رہیں۔',
    kind: SignPhraseKind.info,
    speak: false,
  ),
  SignPhrase(
    id: 'two_way_traffic',
    patterns: [
      ['TWO', 'WAY', 'TRAFFIC'],
      ['TWO', 'WAY'],
      ['ONCOMING', 'TRAFFIC'],
    ],
    title: 'Two-way traffic',
    english: 'Two-way traffic ahead. Keep left.',
    urdu: 'آگے دو طرفہ ٹریفک ہے۔ بائیں رہیں۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'lane_closed',
    patterns: [
      ['LANE', 'CLOSED'],
      ['RIGHT', 'LANE', 'CLOSED'],
      ['LEFT', 'LANE', 'CLOSED'],
    ],
    title: 'Lane closed',
    english: 'Lane closed ahead. Change lane carefully.',
    urdu: 'آگے لین بند ہے۔ احتیاط سے لین بدلیں۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'slippery_road',
    patterns: [
      ['SLIPPERY', 'ROAD'],
      ['SLIPPERY', 'WHEN', 'WET'],
      ['SLIPPERY'],
    ],
    title: 'Slippery road',
    english: 'Slippery road ahead. Drive slowly.',
    urdu: 'آگے سڑک پھسلنی ہے۔ آہستہ چلائیں۔',
    kind: SignPhraseKind.warning,
  ),
  SignPhrase(
    id: 'merge',
    patterns: [
      ['MERGE'],
      ['MERGING', 'TRAFFIC'],
      ['TRAFFIC', 'MERGES'],
    ],
    title: 'Merging traffic',
    english: 'Merging traffic ahead',
    urdu: 'آگے ٹریفک مل رہی ہے۔',
    kind: SignPhraseKind.warning,
  ),
];

/// Splits OCR text into uppercase words and fixes digits that OCR often
/// reads inside words (0→O, 1→I, 5→S, 8→B). Tokens that are mostly digits
/// (like "60") stay numbers.
List<String> signTokens(String raw) {
  final words = raw.toUpperCase().split(RegExp(r'[^A-Z0-9]+'));
  final out = <String>[];
  for (final w in words) {
    if (w.isEmpty) continue;
    final letters = RegExp(r'[A-Z]').allMatches(w).length;
    if (letters == 0 || letters * 2 < w.length) {
      out.add(w);
      continue;
    }
    out.add(
      w
          .replaceAll('0', 'O')
          .replaceAll('1', 'I')
          .replaceAll('5', 'S')
          .replaceAll('8', 'B'),
    );
  }
  return out;
}

/// Letters of difference allowed for a word of [length]. Short words must
/// be exact so "STEP" or "SHOP" never becomes "STOP". Corrected words must
/// also keep their first letter (see [matchSignPhrase]).
int allowedEdits(int length) {
  if (length <= 4) return 0;
  if (length <= 7) return 1;
  return 2;
}

/// Levenshtein distance, stopping early once it passes [max].
int editDistance(String a, String b, {int max = 3}) {
  if (a == b) return 0;
  if ((a.length - b.length).abs() > max) return max + 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i;
    var rowMin = cur[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      final v = [
        prev[j] + 1,
        cur[j - 1] + 1,
        prev[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      cur[j] = v;
      if (v < rowMin) rowMin = v;
    }
    if (rowMin > max) return max + 1;
    prev = cur;
  }
  return prev[b.length];
}

/// Finds the best road-sign phrase in [text], or null.
///
/// Longer matches win (so "NO U TURN" beats "U TURN"), then fewer edits.
/// [minCoverage] rejects text where the phrase is only a small part, e.g.
/// "ALI SCHOOL UNIFORM HOUSE"; use 0 for crops the detector already
/// confirmed as a sign.
SignPhraseMatch? matchSignPhrase(String text, {double minCoverage = 0.5}) {
  final tokens = signTokens(text);
  if (tokens.isEmpty) return null;
  final totalLetters = tokens.fold<int>(0, (n, t) => n + t.length);

  SignPhraseMatch? best;
  var bestLen = 0;
  for (final phrase in signPhrases) {
    for (final pattern in phrase.patterns) {
      final patLen = pattern.fold<int>(0, (n, w) => n + w.length);
      for (var start = 0; start + pattern.length <= tokens.length; start++) {
        var edits = 0;
        var ok = true;
        for (var k = 0; k < pattern.length; k++) {
          final want = pattern[k];
          final got = tokens[start + k];
          final allowed = allowedEdits(want.length);
          final d = editDistance(got, want, max: allowed);
          // A corrected word must still start with the right letter, so
          // "RANGER" never becomes "DANGER".
          if (d > allowed || (d > 0 && got[0] != want[0])) {
            ok = false;
            break;
          }
          edits += d;
        }
        if (!ok) continue;
        final coverage = totalLetters == 0 ? 0.0 : patLen / totalLetters;
        if (coverage < minCoverage) continue;
        final better =
            best == null ||
            patLen > bestLen ||
            (patLen == bestLen && edits < best.edits);
        if (better) {
          best = SignPhraseMatch(
            phrase: phrase,
            edits: edits,
            coverage: coverage > 1 ? 1.0 : coverage,
          );
          bestLen = patLen;
        }
      }
    }
  }
  return best;
}

const _speedWords = {'SPEED', 'LIMIT', 'MAX', 'MAXIMUM', 'KMH', 'KPH', 'MPH'};

/// Speed limit from a text board such as "SPEED LIMIT 60" or "MAX 80 KM/H".
///
/// Unlike [parseSpeedLimit], a speed keyword must be present, so house
/// numbers, shop numbers and distance boards ("ISLAMABAD 15 KM") are
/// ignored. "KM/H", "KM PH" and a number stuck to its unit ("60KMH") count;
/// a bare "KM" does not, because that is a distance.
int? parseBoardSpeedLimit(String text) {
  final words = text
      .toUpperCase()
      .split(RegExp(r'[^A-Z0-9]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  var hasKeyword = false;
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final next = i + 1 < words.length ? words[i + 1] : '';
    if (_speedWords.contains(w) ||
        RegExp(r'^\d{2,3}(KMH|KPH|MPH)$').hasMatch(w) ||
        (w == 'KM' && (next == 'H' || next == 'PH'))) {
      hasKeyword = true;
      break;
    }
  }
  if (!hasKeyword) return null;
  return parseSpeedLimit(text);
}
