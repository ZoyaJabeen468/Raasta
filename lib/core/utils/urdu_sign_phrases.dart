import 'sign_phrases.dart';

/// Urdu wordings of road-sign phrases (M3 Urdu OCR), keyed by
/// [SignPhrase.id] so an Urdu read and an English read of the same
/// bilingual board count as one phrase and share the same voice lines.
///
/// Written as on Pakistani boards (NHA, ICT and Punjab traffic police
/// signage). Spelling variants are listed because boards differ (اسکول and
/// سکول). Matching ignores spaces, diacritics and look-alike letters; see
/// [normalizeUrdu].
const urduPhrasePatterns = <String, List<String>>{
  'stop': ['رکیے', 'رکئے', 'رک جائیے', 'رک جائیں', 'رکنا لازمی ہے'],
  'slow': [
    'آہستہ',
    'آہستہ چلیں',
    'آہستہ چلائیں',
    'آہستہ چلیے',
    'رفتار کم کریں',
    'رفتار آہستہ کریں',
  ],
  'school': ['اسکول', 'سکول', 'آگے اسکول ہے', 'آگے سکول ہے'],
  'hospital': ['ہسپتال', 'اسپتال', 'آگے ہسپتال ہے'],
  'no_horn': [
    'ہارن بجانا منع ہے',
    'ہارن بجانا منع',
    'ہارن نہ بجائیں',
    'ہارن منع ہے',
  ],
  'one_way': ['یک طرفہ', 'یکطرفہ', 'یک طرفہ ٹریفک', 'ون وے'],
  'wrong_way': ['غلط سمت', 'غلط راستہ'],
  'no_entry': ['داخلہ ممنوع', 'داخلہ منع ہے', 'داخلہ منع', 'داخلہ بند ہے'],
  'no_u_turn': ['یو ٹرن منع ہے', 'یو ٹرن منع', 'یو ٹرن ممنوع'],
  'u_turn': ['یو ٹرن'],
  'no_left_turn': ['بائیں مڑنا منع ہے', 'بائیں مڑنا منع'],
  'no_right_turn': ['دائیں مڑنا منع ہے', 'دائیں مڑنا منع'],
  'no_overtaking': [
    'اوور ٹیک کرنا منع ہے',
    'اوورٹیک کرنا منع ہے',
    'اوور ٹیک منع ہے',
    'اوورٹیک منع',
  ],
  'no_parking': [
    'پارکنگ ممنوع',
    'پارکنگ منع ہے',
    'پارکنگ منع',
    'یہاں گاڑی کھڑی کرنا منع ہے',
  ],
  'no_stopping': ['رکنا منع ہے', 'یہاں رکنا منع ہے'],
  'give_way': ['راستہ دیں', 'راستہ دیجیے'],
  'keep_left': ['بائیں جانب رہیں', 'بائیں ہاتھ چلیں', 'بائیں چلیں'],
  'keep_right': ['دائیں جانب رہیں', 'دائیں ہاتھ چلیں'],
  'danger': ['خطرہ', 'خطرہ ہے', 'آگے خطرہ ہے'],
  'sharp_turn': ['خطرناک موڑ', 'تیز موڑ', 'آگے موڑ ہے', 'اندھا موڑ'],
  'speed_breaker': ['سپیڈ بریکر', 'اسپیڈ بریکر', 'آگے سپیڈ بریکر ہے'],
  'road_work': [
    'کام جاری ہے',
    'سڑک پر کام جاری ہے',
    'تعمیراتی کام جاری ہے',
  ],
  'road_closed': ['سڑک بند ہے', 'راستہ بند ہے'],
  'diversion': ['متبادل راستہ', 'عارضی راستہ'],
  'accident_zone': ['حادثات کا علاقہ', 'حادثات والا علاقہ', 'حادثات'],
  'narrow_bridge': ['تنگ پل', 'آگے پل ہے'],
  'narrow_road': ['تنگ سڑک', 'سڑک تنگ ہے', 'یک رویہ سڑک'],
  'roundabout': ['گول چکر', 'گول چوک'],
  'pedestrian_crossing': ['پیدل گزرگاہ', 'پیدل چلنے والوں کا راستہ'],
  'railway_crossing': ['ریلوے پھاٹک', 'ریلوے کراسنگ', 'پھاٹک'],
  'toll_plaza': ['ٹول پلازہ', 'ٹول پلازا'],
  'bus_stop': ['بس اسٹاپ', 'بس سٹاپ'],
  'seat_belt': ['سیٹ بیلٹ باندھیں', 'حفاظتی بیلٹ باندھیں', 'سیٹ بیلٹ'],
  'lane_discipline': ['لین کی پابندی کریں', 'اپنی لین میں رہیں'],
  'two_way_traffic': ['دو طرفہ ٹریفک', 'دو طرفہ'],
  'lane_closed': ['لین بند ہے'],
  'slippery_road': ['پھسلنی سڑک', 'سڑک پھسلنی ہے'],
  'merge': ['ٹریفک مل رہی ہے'],
};

/// Letters treated as the same, because Tesseract and different fonts mix
/// them up: Arabic vs Urdu yeh/kaf/heh, final yeh, noon ghunna, hamza
/// carriers.
const _sameLetter = <int, int>{
  0x064A: 0x06CC, // ي → ی
  0x0649: 0x06CC, // ى → ی
  0x06D2: 0x06CC, // ے → ی
  0x06D3: 0x06CC, // ۓ → ی
  0x0626: 0x06CC, // ئ → ی
  0x0643: 0x06A9, // ك → ک
  0x0647: 0x06C1, // ه → ہ
  0x0629: 0x06C1, // ة → ہ
  0x06C3: 0x06C1, // ۃ → ہ
  0x06C2: 0x06C1, // ۂ → ہ
  0x06BE: 0x06C1, // ھ → ہ
  0x06BA: 0x0646, // ں → ن
  0x0622: 0x0627, // آ → ا
  0x0623: 0x0627, // أ → ا
  0x0625: 0x0627, // إ → ا
  0x0624: 0x0648, // ؤ → و
};

bool _isDiacritic(int c) =>
    (c >= 0x064B && c <= 0x065F) ||
    c == 0x0670 ||
    (c >= 0x06D6 && c <= 0x06ED) ||
    c == 0x0640; // tatweel

/// Western digit for Arabic-Indic (٠–٩) and Urdu/Persian (۰–۹) digits, or
/// -1.
int _digit(int c) {
  if (c >= 0x0660 && c <= 0x0669) return c - 0x0660;
  if (c >= 0x06F0 && c <= 0x06F9) return c - 0x06F0;
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  return -1;
}

/// Urdu text reduced for matching: no spaces, punctuation or diacritics,
/// look-alike letters merged, digits as 0–9. Latin letters are dropped.
String normalizeUrdu(String raw) {
  final out = StringBuffer();
  for (final c in raw.runes) {
    final d = _digit(c);
    if (d >= 0) {
      out.writeCharCode(0x30 + d);
      continue;
    }
    if (_isDiacritic(c)) continue;
    if (c < 0x0600 || c > 0x06FF) continue;
    out.writeCharCode(_sameLetter[c] ?? c);
  }
  return out.toString();
}

/// True if [text] contains at least [minLetters] Urdu/Arabic letters.
bool containsUrdu(String text, {int minLetters = 2}) {
  var n = 0;
  for (final c in text.runes) {
    if (c >= 0x0621 && c <= 0x06FF && !_isDiacritic(c) && _digit(c) < 0) {
      if (++n >= minLetters) return true;
    }
  }
  return false;
}

/// Letters of difference allowed for a pattern of [length] letters.
/// Short words must be exact so "رکیں" never matches a random word.
int urduAllowedEdits(int length) {
  if (length <= 4) return 0;
  if (length <= 8) return 1;
  return 2;
}

/// Smallest edit distance between [pattern] and any substring of [text]
/// (free start and end in [text]).
int substringEditDistance(String pattern, String text) {
  final p = pattern.runes.toList();
  final t = text.runes.toList();
  if (p.isEmpty) return 0;
  if (t.isEmpty) return p.length;
  var prev = List<int>.generate(p.length + 1, (i) => i);
  var best = prev[p.length];
  for (var j = 1; j <= t.length; j++) {
    final cur = List<int>.filled(p.length + 1, 0);
    for (var i = 1; i <= p.length; i++) {
      final cost = p[i - 1] == t[j - 1] ? 0 : 1;
      final a = prev[i] + 1;
      final b = cur[i - 1] + 1;
      final c = prev[i - 1] + cost;
      cur[i] = a < b ? (a < c ? a : c) : (b < c ? b : c);
    }
    if (cur[p.length] < best) best = cur[p.length];
    prev = cur;
  }
  return best;
}

final Map<String, SignPhrase> _phraseById = {
  for (final p in signPhrases) p.id: p,
};

/// Normalized patterns, built once: (phrase, normalized pattern).
final List<(SignPhrase, String)> _urduPatterns = [
  for (final entry in urduPhrasePatterns.entries)
    if (_phraseById[entry.key] != null)
      for (final pattern in entry.value)
        (_phraseById[entry.key]!, normalizeUrdu(pattern)),
];

/// Finds the best road-sign phrase in Urdu [text], or null.
///
/// Longer patterns win (so "یو ٹرن منع" beats "یو ٹرن"); each corrected
/// letter counts against a pattern twice.
/// [minCoverage] rejects text where the phrase is only a small part, such
/// as a shop board; use 0 for crops the detector already confirmed.
SignPhraseMatch? matchUrduSignPhrase(String text, {double minCoverage = 0.4}) {
  final norm = normalizeUrdu(text);
  final letters = norm.replaceAll(RegExp(r'[0-9]'), '');
  final total = letters.runes.length;
  if (total < 3) return null;

  SignPhraseMatch? best;
  var bestScore = -1;
  for (final (phrase, pattern) in _urduPatterns) {
    final len = pattern.runes.length;
    if (len == 0) continue;
    final allowed = urduAllowedEdits(len);
    final edits = allowed == 0
        ? (letters.contains(pattern) ? 0 : 1)
        : substringEditDistance(pattern, letters);
    if (edits > allowed) continue;
    final coverage = len / total;
    if (coverage < minCoverage) continue;
    // Each corrected letter costs two, so an exact shorter wording beats a
    // longer one that needed fixing.
    final score = len - 2 * edits;
    if (score > bestScore) {
      best = SignPhraseMatch(
        phrase: phrase,
        edits: edits,
        coverage: coverage > 1 ? 1.0 : coverage,
      );
      bestScore = score;
    }
  }
  return best;
}

/// Urdu speed words: حد رفتار (speed limit), رفتار (speed),
/// کلومیٹر (kilometre).
const _urduSpeedWords = ['حدرفتار', 'رفتار', 'کلومیٹرفیگھنٹہ'];

/// Speed limit from an Urdu board such as "حد رفتار ۶۰". A speed word must be
/// present, so distances ("اسلام آباد ۱۵ کلومیٹر") are ignored.
int? parseUrduSpeedLimit(String text) {
  final norm = normalizeUrdu(text);
  final hasWord = _urduSpeedWords.any(
    (w) => norm.contains(normalizeUrdu(w)),
  );
  if (!hasWord) return null;
  for (final m in RegExp(r'\d{2,3}').allMatches(norm)) {
    final v = int.parse(m.group(0)!);
    if (v >= 10 && v <= 120 && v % 5 == 0) return v;
  }
  return null;
}

/// Lines of Urdu OCR output plus each pair of neighbouring lines, because a
/// board often splits one phrase over two lines ("ہارن بجانا" / "منع ہے").
List<String> urduCandidateLines(String text) {
  final lines = text
      .split(RegExp(r'[\r\n]+'))
      .map((l) => l.trim())
      .where((l) => containsUrdu(l) || RegExp(r'[0-9۰-۹٠-٩]').hasMatch(l))
      .toList();
  return [
    ...lines,
    for (var i = 0; i + 1 < lines.length; i++) '${lines[i]} ${lines[i + 1]}',
  ];
}
