import 'package:flutter_test/flutter_test.dart';

import 'package:raasta/core/utils/sign_phrases.dart';
import 'package:raasta/core/utils/urdu_sign_phrases.dart';

String? id(String text, {double minCoverage = 0.4}) =>
    matchUrduSignPhrase(text, minCoverage: minCoverage)?.phrase.id;

void main() {
  group('normalizeUrdu', () {
    test('drops spaces, punctuation, diacritics and Latin letters', () {
      expect(normalizeUrdu('یک طرفہ!'), normalizeUrdu('یکطرفہ'));
      expect(normalizeUrdu('رُکیے'), normalizeUrdu('رکیے'));
      expect(normalizeUrdu('STOP رکیے'), normalizeUrdu('رکیے'));
    });

    test('merges Arabic and Urdu look-alike letters', () {
      expect(normalizeUrdu('رکيے'), normalizeUrdu('رکیے')); // ي
      expect(normalizeUrdu('آهسته'), normalizeUrdu('آہستہ')); // ه
      expect(normalizeUrdu('سكول'), normalizeUrdu('سکول')); // ك
      expect(normalizeUrdu('چلیں'), normalizeUrdu('چلین')); // ں
    });

    test('Urdu and Arabic digits become 0-9', () {
      expect(normalizeUrdu('۶۰'), '60');
      expect(normalizeUrdu('١٠٠'), '100');
    });
  });

  group('matchUrduSignPhrase: exact text', () {
    test('common Pakistani Urdu sign wordings', () {
      expect(id('رکیے'), 'stop');
      expect(id('آہستہ چلیں'), 'slow');
      expect(id('آگے اسکول ہے'), 'school');
      expect(id('سکول'), 'school');
      expect(id('ہارن بجانا منع ہے'), 'no_horn');
      expect(id('یک طرفہ'), 'one_way');
      expect(id('داخلہ ممنوع'), 'no_entry');
      expect(id('سپیڈ بریکر'), 'speed_breaker');
      expect(id('گول چکر'), 'roundabout');
      expect(id('ریلوے پھاٹک'), 'railway_crossing');
      expect(id('ٹول پلازہ'), 'toll_plaza');
    });

    test('longer wording wins over a shorter one inside it', () {
      expect(id('یو ٹرن منع ہے'), 'no_u_turn');
      expect(id('یو ٹرن'), 'u_turn');
      expect(id('بس اسٹاپ'), 'bus_stop');
    });

    test('an exact shorter wording beats a longer one that needs fixing', () {
      final m = matchUrduSignPhrase('آہستہ چلیں');
      expect(m?.phrase.id, 'slow');
      expect(m?.edits, 0);
    });
  });

  group('matchUrduSignPhrase: OCR mistakes', () {
    test('Arabic letter forms from Tesseract', () {
      expect(id('رکيے'), 'stop');
      expect(id('آهسته چليں'), 'slow');
      expect(id('اسپيڈ بريکر'), 'speed_breaker');
      expect(id('پهاٹک'), 'railway_crossing');
    });

    test('words joined or split wrongly', () {
      expect(id('ہارنبجانا منع ہے'), 'no_horn');
      expect(id('داخلہ ممنو ع'), 'no_entry');
    });

    test('one wrong letter in a long phrase is fixed', () {
      final m = matchUrduSignPhrase('ہارن بجانا منغ ہے');
      expect(m?.phrase.id, 'no_horn');
      expect(m?.edits, 1);
    });
  });

  group('matchUrduSignPhrase: noise', () {
    test('shop boards and greetings are ignored', () {
      expect(id('محمد علی جنرل اسٹور'), isNull);
      expect(id('خوش آمدید'), isNull);
      expect(id('علی پبلک اسکول سسٹم اور اکیڈمی برائے طلبہ'), isNull);
    });

    test('distance boards, Latin text and empty text are ignored', () {
      expect(id('اسلام آباد ۱۵ کلومیٹر'), isNull);
      expect(id('abc'), isNull);
      expect(id(''), isNull);
    });

    test('a detector-confirmed crop accepts any coverage', () {
      expect(
        id('علی پبلک اسکول سسٹم اور اکیڈمی برائے طلبہ', minCoverage: 0),
        'school',
      );
    });
  });

  group('parseUrduSpeedLimit', () {
    test('reads limits with a speed word', () {
      expect(parseUrduSpeedLimit('حد رفتار ۶۰'), 60);
      expect(parseUrduSpeedLimit('حد رفتار 80'), 80);
      expect(parseUrduSpeedLimit('رفتار ١٠٠'), 100);
    });

    test('needs a speed word', () {
      expect(parseUrduSpeedLimit('اسلام آباد ۱۵ کلومیٹر'), isNull);
      expect(parseUrduSpeedLimit('مکان نمبر ۶۰'), isNull);
      expect(parseUrduSpeedLimit('آگے اسکول ہے'), isNull);
    });
  });

  group('urduCandidateLines', () {
    test('lines plus neighbouring pairs, Urdu only', () {
      final lines = urduCandidateLines('ہارن بجانا\nمنع ہے\nABC');
      expect(lines, contains('ہارن بجانا'));
      expect(lines, contains('ہارن بجانا منع ہے'));
      expect(lines, isNot(contains('ABC')));
    });

    test('a phrase split over two lines is found', () {
      final found = urduCandidateLines('ہارن بجانا\nمنع ہے')
          .map((l) => matchUrduSignPhrase(l)?.phrase.id)
          .whereType<String>();
      expect(found, contains('no_horn'));
    });
  });

  test('every Urdu pattern belongs to an English phrase', () {
    final ids = {for (final p in signPhrases) p.id};
    for (final key in urduPhrasePatterns.keys) {
      expect(ids, contains(key), reason: key);
      expect(urduPhrasePatterns[key], isNotEmpty, reason: key);
    }
  });

  test('containsUrdu', () {
    expect(containsUrdu('رکیے'), isTrue);
    expect(containsUrdu('STOP 60'), isFalse);
    expect(containsUrdu('۶۰'), isFalse);
  });
}
