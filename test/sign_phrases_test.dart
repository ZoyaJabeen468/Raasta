import 'package:flutter_test/flutter_test.dart';

import 'package:raasta/core/utils/sign_phrases.dart';

String? id(String text, {double minCoverage = 0.5}) =>
    matchSignPhrase(text, minCoverage: minCoverage)?.phrase.id;

void main() {
  group('matchSignPhrase: exact text', () {
    test('common Pakistani road-sign phrases', () {
      expect(id('STOP'), 'stop');
      expect(id('DRIVE SLOW'), 'slow');
      expect(id('SCHOOL AHEAD'), 'school');
      expect(id('NO HORN'), 'no_horn');
      expect(id('ONE WAY'), 'one_way');
      expect(id('SPEED BREAKER AHEAD'), 'speed_breaker');
      expect(id('MEN AT WORK'), 'road_work');
      expect(id('GIVE WAY'), 'give_way');
      expect(id('TOLL PLAZA 2 KM'), 'toll_plaza');
    });

    test('lane and traffic boards added after phone tests', () {
      expect(id('SINGLE LANE TRAFFIC'), 'narrow_road');
      expect(id('SINGLE\nLANE\nTRAFFIC'), 'narrow_road');
      expect(id('TWO WAY TRAFFIC'), 'two_way_traffic');
      expect(id('RIGHT LANE CLOSED'), 'lane_closed');
      expect(id('SLIPPERY WHEN WET'), 'slippery_road');
      expect(id('MERGING TRAFFIC'), 'merge');
      expect(id('ONE WAY'), 'one_way');
    });

    test('handles line breaks, punctuation and lowercase', () {
      expect(id('No\nU-Turn'), 'no_u_turn');
      expect(id('diversion ahead!'), 'diversion');
    });

    test('longer wording wins over a shorter one inside it', () {
      expect(id('NO U TURN'), 'no_u_turn');
      expect(id('U TURN'), 'u_turn');
      expect(id('BUS STOP'), 'bus_stop');
      expect(id('NO PARKING'), 'no_parking');
    });
  });

  group('matchSignPhrase: OCR mistakes', () {
    test('digits read inside words are fixed', () {
      expect(id('5TOP'), 'stop');
      expect(id('SL0W'), 'slow');
      expect(id('SCH0OL AHEAD'), 'school');
      expect(id('NO 0VERTAKING'), 'no_overtaking');
    });

    test('one wrong letter in a long word is fixed', () {
      final m = matchSignPhrase('PEDESTRlAN CROSSING');
      expect(m?.phrase.id, 'pedestrian_crossing');
      expect(m?.edits, 1);
    });

    test('short words must be exact', () {
      expect(id('STEP'), isNull);
      expect(id('SHOP'), isNull);
      expect(id('SLOT'), isNull);
    });

    test('a corrected word must keep its first letter', () {
      expect(id('RANGER'), isNull);
      expect(id('DANGER'), 'danger');
    });
  });

  group('matchSignPhrase: noise', () {
    test('shop boards that only contain a phrase word are ignored', () {
      expect(id('ALI GENERAL STORE SCHOOL UNIFORMS'), isNull);
      expect(id('THE CITY SCHOOL'), isNull);
    });

    test('a detector-confirmed crop accepts any coverage', () {
      expect(id('THE CITY SCHOOL', minCoverage: 0), 'school');
    });

    test('random text and distance boards are ignored', () {
      expect(id('ISLAMABAD 15 KM'), isNull);
      expect(id('LEJ 1234'), isNull);
      expect(id(''), isNull);
    });
  });

  group('signTokens', () {
    test('keeps numbers, fixes digits inside words', () {
      expect(signTokens('SPEED LIMIT 60'), ['SPEED', 'LIMIT', '60']);
      expect(signTokens('SL0W'), ['SLOW']);
      expect(signTokens('U-TURN'), ['U', 'TURN']);
    });
  });

  group('editDistance', () {
    test('counts letter changes', () {
      expect(editDistance('STOP', 'STOP'), 0);
      expect(editDistance('SCHOOL', 'SCH0OL'), 1);
      expect(editDistance('BREAKER', 'BREAKERS'), 1);
    });
  });

  group('parseBoardSpeedLimit', () {
    test('reads limits on text boards', () {
      expect(parseBoardSpeedLimit('SPEED LIMIT 60'), 60);
      expect(parseBoardSpeedLimit('MAX SPEED 80 KM/H'), 80);
      expect(parseBoardSpeedLimit('MAXIMUM 100'), 100);
      expect(parseBoardSpeedLimit('60 KM/H'), 60);
      expect(parseBoardSpeedLimit('40KMH'), 40);
    });

    test('needs a speed keyword', () {
      expect(parseBoardSpeedLimit('HOUSE 60'), isNull);
      expect(parseBoardSpeedLimit('ISLAMABAD 15 KM'), isNull);
      expect(parseBoardSpeedLimit('RAWALPINDI 25 KM'), isNull);
      expect(parseBoardSpeedLimit('SCHOOL AHEAD'), isNull);
    });
  });

  test('every phrase has voice lines and unique id', () {
    final ids = <String>{};
    for (final p in signPhrases) {
      expect(ids.add(p.id), isTrue, reason: 'duplicate ${p.id}');
      expect(p.english, isNotEmpty, reason: p.id);
      expect(p.urdu, isNotEmpty, reason: p.id);
      expect(p.patterns, isNotEmpty, reason: p.id);
      for (final pattern in p.patterns) {
        for (final word in pattern) {
          expect(word, word.toUpperCase(), reason: p.id);
        }
      }
    }
  });
}
