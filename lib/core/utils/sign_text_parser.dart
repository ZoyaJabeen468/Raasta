/// Cleaned OCR text from a sign crop plus the speed limit it shows, if any.
class SignText {
  const SignText({
    required this.text,
    this.speedLimit,
    this.title = 'Traffic sign',
    this.english = 'Traffic sign ahead',
    this.urdu = 'آگے ٹریفک نشان ہے۔',
  });

  /// Uppercase, single-spaced. Empty when nothing was read.
  final String text;

  /// km/h when the text holds a plausible speed-limit number, else null.
  final int? speedLimit;

  /// Short card title, e.g. "Limit 40" or "Stop".
  final String title;

  final String english;
  final String urdu;

  /// True when the text is a specific board, not a generic catch-all.
  bool get hasSpokenMeaning =>
      speedLimit != null || (title.isNotEmpty && title != 'Traffic sign');
}

/// Pure Dart (no plugins) so it can be unit tested without a device.
SignText parseSignText(String raw) {
  final text = cleanSignText(raw);
  final limit = parseSpeedLimit(text);
  final meaning = _meaningFor(text, limit);
  return SignText(
    text: text,
    speedLimit: limit,
    title: meaning.title,
    english: meaning.english,
    urdu: meaning.urdu,
  );
}

/// Uppercases and collapses all whitespace (including line breaks) to
/// single spaces.
String cleanSignText(String raw) =>
    raw.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// Returns the first standalone 2–3 digit number from 10 to 120 that is a
/// multiple of 5 (10, 15, … 120). Everything else is ignored.
///
/// OCR often reads digits as look-alike letters (O→0, I/L→1, S→5). Those are
/// fixed only when the token is otherwise numeric, so words like "STOP" or
/// "SLOW" never turn into numbers. A trailing unit (KM, KMH, KPH, MPH) is
/// allowed, e.g. "60KMH".
int? parseSpeedLimit(String text) {
  final tokens = text.toUpperCase().split(RegExp(r'[^A-Z0-9]+'));
  for (final token in tokens) {
    final value = _speedFromToken(token);
    if (value != null) return value;
  }
  return null;
}

const _unitSuffixes = ['KMH', 'KPH', 'MPH', 'KM'];
const _lookAlikes = {'O': '0', 'I': '1', 'L': '1', 'S': '5'};

int? _speedFromToken(String token) {
  var core = token;
  for (final unit in _unitSuffixes) {
    if (core.length > unit.length && core.endsWith(unit)) {
      core = core.substring(0, core.length - unit.length);
      break;
    }
  }
  if (core.length < 2 || core.length > 3) return null;
  if (!core.contains(RegExp(r'[0-9]'))) return null;

  final digits = StringBuffer();
  for (final ch in core.split('')) {
    if (RegExp(r'[0-9]').hasMatch(ch)) {
      digits.write(ch);
    } else if (_lookAlikes.containsKey(ch)) {
      digits.write(_lookAlikes[ch]);
    } else {
      return null;
    }
  }

  final s = digits.toString();
  if (s.startsWith('0')) return null;
  final value = int.parse(s);
  if (value < 10 || value > 120 || value % 5 != 0) return null;
  return value;
}

class _Meaning {
  const _Meaning(this.title, this.english, this.urdu);
  final String title;
  final String english;
  final String urdu;
}

const _generic = _Meaning(
  'Traffic sign',
  'Traffic sign ahead',
  'آگے ٹریفک نشان ہے۔',
);

bool _hasPhrase(String text, String phrase) => text.contains(phrase);

bool _hasWord(String text, String word) =>
    RegExp('\\b${RegExp.escape(word)}\\b').hasMatch(text);

_Meaning _meaningFor(String text, int? limit) {
  if (text.isEmpty) return _generic;

  if (_hasPhrase(text, 'NO ENTRY') || _hasPhrase(text, 'DO NOT ENTER')) {
    return const _Meaning(
      'No entry',
      'No entry ahead',
      'آگے داخلہ ممنوع ہے۔',
    );
  }
  if (_hasPhrase(text, 'GIVE WAY') || _hasWord(text, 'YIELD')) {
    return const _Meaning('Give way', 'Give way ahead', 'آگے راستہ دینے کا نشان ہے۔');
  }
  if (_hasWord(text, 'STOP') &&
      !_hasPhrase(text, 'DO NOT STOP') &&
      !_hasPhrase(text, 'NO STOP')) {
    return const _Meaning('Stop', 'Stop ahead', 'آگے رکو۔');
  }

  final goSlow =
      _hasPhrase(text, 'GO SLOW') ||
      _hasPhrase(text, 'SLOW DOWN') ||
      _hasWord(text, 'SLOW');

  if (goSlow && limit != null) {
    return _Meaning(
      'Limit $limit',
      'Go slow. Speed limit $limit',
      'رفتار کم کریں۔ رفتار کی حد $limit ہے۔',
    );
  }
  if (limit != null) {
    return _Meaning(
      'Limit $limit',
      'Speed limit $limit',
      'رفتار کی حد $limit ہے۔',
    );
  }
  if (goSlow) {
    return const _Meaning('Go slow', 'Go slow', 'رفتار کم کریں۔');
  }

  if (_hasPhrase(text, 'SPEED BREAKER') ||
      _hasPhrase(text, 'SPEED BUMP') ||
      _hasWord(text, 'HUMP') ||
      _hasWord(text, 'BREAKER')) {
    return const _Meaning(
      'Speed breaker',
      'Speed breaker ahead',
      'آگے سپیڈ بریکر ہے۔',
    );
  }
  if (_hasWord(text, 'SCHOOL')) {
    return const _Meaning('School', 'School ahead', 'آگے سکول ہے۔');
  }
  if (_hasWord(text, 'HOSPITAL')) {
    return const _Meaning('Hospital', 'Hospital ahead', 'آگے ہسپتال ہے۔');
  }
  if (_hasPhrase(text, 'NO PARKING')) {
    return const _Meaning('No parking', 'No parking', 'پارکنگ منع ہے۔');
  }
  if (_hasPhrase(text, 'NO HORN')) {
    return const _Meaning('No horn', 'No horn', 'ہارن منع ہے۔');
  }
  if (_hasPhrase(text, 'U TURN') || _hasPhrase(text, 'U-TURN')) {
    return const _Meaning('U-turn', 'U-turn ahead', 'آگے یو ٹرن ہے۔');
  }
  if (_hasWord(text, 'CROSSING') ||
      _hasWord(text, 'PEDESTRIAN') ||
      _hasWord(text, 'ZEBRA')) {
    return const _Meaning(
      'Crossing',
      'Pedestrian crossing ahead',
      'آگے پیدل عبور کا نشان ہے۔',
    );
  }

  return _generic;
}
