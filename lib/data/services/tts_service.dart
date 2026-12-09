import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../models/hazard_phrases.dart';
import '../models/hazard_type.dart';
import '../models/language_preference.dart';
import 'hazard_detector.dart';

class TtsService {
  TtsService() : _tts = FlutterTts();

  final FlutterTts _tts;
  bool _ready = false;
  bool _speaking = false;
  bool _signSpeaking = false;
  DateTime? _lastAnnounceAt;
  HazardType? _lastHazardType;
  /// A warning from the other slot (road vs life) that arrived while
  /// speaking; it is said right after.
  _HazardSpeech? _pending;

  /// Cached result of probing the device for an Urdu-capable locale.
  String? _urduLocale;
  bool _urduProbed = false;

  static const _minGap = Duration(seconds: 5);

  /// Opens the engine so the first sign is not waiting on setup.
  Future<void> warmUp() => _ensure();

  Future<void> _ensure() async {
    if (_ready) return;
    await _tts.setVolume(1);
    await _tts.setSpeechRate(0.47);
    await _tts.setPitch(1);
    await _tts.awaitSpeakCompletion(true);
    // Android: prefer installed engines; iOS uses AVSpeech.
    try {
      await _tts.setSharedInstance(true);
    } catch (_) {}
    _ready = true;
  }

  /// Prefer a real Urdu voice. Many phones only have English installed —
  /// without this, Urdu text is skipped or garbled.
  Future<String?> _resolveUrduLocale() async {
    if (_urduProbed) return _urduLocale;
    _urduProbed = true;

    final preferred = <String>[
      'ur-PK',
      'ur_PK',
      'ur-IN',
      'ur_IN',
      'ur',
    ];

    try {
      final raw = await _tts.getLanguages;
      final available = <String>[];
      if (raw is List) {
        for (final item in raw) {
          available.add(item.toString());
        }
      }

      String norm(String s) =>
          s.toLowerCase().replaceAll('_', '-').trim();

      final normalized = {for (final a in available) norm(a): a};

      for (final want in preferred) {
        final key = norm(want);
        if (normalized.containsKey(key)) {
          _urduLocale = normalized[key];
          return _urduLocale;
        }
        // Match prefix e.g. "ur-*"
        for (final entry in normalized.entries) {
          if (entry.key == 'ur' || entry.key.startsWith('ur-')) {
            _urduLocale = entry.value;
            return _urduLocale;
          }
        }
      }
    } catch (e) {
      debugPrint('TTS language probe failed: $e');
    }

    // Last attempt: ask the engine directly (returns 1 on success on Android).
    for (final code in preferred) {
      try {
        final result = await _tts.isLanguageAvailable(code);
        if (result == true || result == 1) {
          _urduLocale = code;
          return _urduLocale;
        }
      } catch (_) {}
    }

    _urduLocale = null;
    return null;
  }

  Future<bool> _setEnglish() async {
    final r = await _tts.setLanguage('en-US');
    return r == 1 || r == true || r == null;
  }

  Future<bool> _setUrdu() async {
    final locale = await _resolveUrduLocale();
    if (locale == null) return false;
    final r = await _tts.setLanguage(locale);
    return r == 1 || r == true || r == null;
  }

  /// `focus: true` asks Android for short audio focus, so music from another
  /// app gets quieter while RAASTA speaks and returns after (A14).
  Future<void> _speak(String text) async {
    if (text.trim().isEmpty) return;
    await _tts.speak(text, focus: true);
  }

  /// Test alert for onboarding / settings.
  /// Returns `false` if Urdu was requested but no Urdu voice is installed.
  Future<bool> speakSample(LanguagePreference language) async {
    await _ensure();
    await _tts.stop();

    switch (language) {
      case LanguagePreference.english:
        await _setEnglish();
        await _speak(LanguagePreference.english.samplePhrase);
        return true;

      case LanguagePreference.urdu:
        final ok = await _setUrdu();
        if (!ok) {
          // Fallback so the user still hears something, then report failure.
          await _setEnglish();
          await _speak(
            'Urdu voice is not installed on this phone. '
            'Please install Urdu in Text-to-speech settings.',
          );
          return false;
        }
        await _speak(LanguagePreference.urdu.samplePhrase);
        return true;

      case LanguagePreference.bilingual:
        await _setEnglish();
        await _speak(LanguagePreference.english.samplePhrase);
        final ok = await _setUrdu();
        if (!ok) return false;
        // Short pause between languages so both are clear.
        await Future<void>.delayed(const Duration(milliseconds: 280));
        await _speak(LanguagePreference.urdu.samplePhrase);
        return true;
    }
  }

  /// Speaks a short warning for [type] in the driver's language.
  Future<void> announceHazard(
    HazardType type,
    LanguagePreference language, {
    HazardRange? range,
    int? etaSeconds,
    int count = 1,
    bool roadside = false,
    bool urgent = false,
    bool crowd = false,
    bool unsureAnimal = false,
  }) async {
    final speech = _HazardSpeech(
      type: type,
      language: language,
      range: range,
      etaSeconds: etaSeconds,
      count: count,
      roadside: roadside,
      urgent: urgent,
      crowd: crowd,
      unsureAnimal: unsureAnimal,
    );
    if (type == HazardType.crack && _speaking) return;
    if (_speaking) {
      final current = _lastHazardType;
      final otherSlot = current != null &&
          ((type.isLifeHazard && current.isRoadHazard) ||
              (type.isRoadHazard && current.isLifeHazard));
      if (otherSlot && type != HazardType.crack) _pending = speech;
      return;
    }
    final now = DateTime.now();
    final last = _lastHazardType;
    final sameSlot = last != null &&
        ((type.isRoadHazard && last.isRoadHazard) ||
            (type.isLifeHazard && last.isLifeHazard));
    if (sameSlot &&
        _lastAnnounceAt != null &&
        now.difference(_lastAnnounceAt!) < _minGap) {
      return;
    }
    _speaking = true;
    _lastAnnounceAt = now;
    _lastHazardType = type;
    try {
      await _ensure();
      await _tts.stop();
      await _announceBoth(speech);
    } finally {
      _speaking = false;
      final next = _pending;
      if (next != null) {
        _pending = null;
        await announceHazard(
          next.type,
          next.language,
          range: next.range,
          etaSeconds: next.etaSeconds,
          count: next.count,
          roadside: next.roadside,
          urgent: next.urgent,
          crowd: next.crowd,
          unsureAnimal: next.unsureAnimal,
        );
      }
    }
  }

  Future<void> _announceBoth(_HazardSpeech s) async {
    final language = s.language;
    final en = HazardPhrases.english(
      s.type,
      range: s.range,
      etaSeconds: s.etaSeconds,
      count: s.count,
      roadside: s.roadside,
      urgent: s.urgent,
      crowd: s.crowd,
      unsureAnimal: s.unsureAnimal,
    );
    final ur = HazardPhrases.urdu(
      s.type,
      range: s.range,
      etaSeconds: s.etaSeconds,
      count: s.count,
      roadside: s.roadside,
      urgent: s.urgent,
      crowd: s.crowd,
      unsureAnimal: s.unsureAnimal,
    );
    if (language == LanguagePreference.english) {
      await _setEnglish();
      await _speak(en);
      return;
    }

    if (language == LanguagePreference.urdu) {
      if (await _setUrdu()) {
        await _speak(ur);
      } else {
        await _setEnglish();
        await _speak(en);
      }
      return;
    }

    // Bilingual: English first, then Urdu with its own voice.
    await _setEnglish();
    await _speak(en);
    if (await _setUrdu()) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await _speak(ur);
    }
  }

  /// M6: the most urgent warning. Interrupts whatever is being spoken instead
  /// of waiting for a free slot, so it is never dropped.
  Future<void> announceWrongWay(LanguagePreference language) async {
    _pending = null;
    _speaking = true;
    _lastAnnounceAt = DateTime.now();
    _lastHazardType = HazardType.wrongWay;
    try {
      await _ensure();
      await _tts.stop();
      await _announceBoth(
        _HazardSpeech(type: HazardType.wrongWay, language: language),
      );
    } finally {
      _speaking = false;
    }
  }

  /// Speaks an overspeed warning in the driver's preferred language.
  /// [severe]: far over the limit, so the stronger "slow down now".
  Future<void> announceOverspeed(
    LanguagePreference language, {
    required int limitKph,
    bool severe = false,
  }) async {
    await _ensure();
    await _tts.stop();

    final en = severe
        ? 'Slow down now. You are far over the $limitKph kilometres per '
              'hour limit.'
        : 'Slow down. Speed limit is $limitKph kilometres per hour.';
    final ur = severe
        ? 'فوراً رفتار کم کریں۔ آپ $limitKph کلومیٹر فی گھنٹہ کی حد سے بہت '
              'زیادہ تیز ہیں۔'
        : 'رفتار کم کریں۔ رفتار کی حد $limitKph کلومیٹر فی گھنٹہ ہے۔';

    if (language == LanguagePreference.english) {
      await _setEnglish();
      await _speak(en);
      return;
    }

    if (language == LanguagePreference.urdu) {
      if (await _setUrdu()) {
        await _speak(ur);
      } else {
        await _setEnglish();
        await _speak(en);
      }
      return;
    }

    await _setEnglish();
    await _speak(en);
    if (await _setUrdu()) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await _speak(ur);
    }
  }

  /// Speaks a road-sign notice. Lower priority than hazards: skipped while a
  /// hazard is speaking or was announced within the hazard gap, and abandoned
  /// mid-way if a hazard starts (hazards call `stop()` and take over).
  ///
  /// Returns `true` if the sign was (at least partly) spoken.
  Future<bool> announceSign(
    LanguagePreference language, {
    required String english,
    required String urdu,
  }) async {
    if (_speaking || _signSpeaking) return false;
    // Only yield to a recent hazard. Sign-to-sign must not wait 5s.
    final last = _lastAnnounceAt;
    if (last != null && DateTime.now().difference(last) < _minGap) {
      return false;
    }
    _signSpeaking = true;
    try {
      await _ensure();
      if (_speaking) return false;
      await _tts.setSpeechRate(0.56);

      if (language == LanguagePreference.english) {
        await _setEnglish();
        if (!_speaking) await _speak(english);
        return true;
      }

      if (language == LanguagePreference.urdu) {
        final hasUrdu = await _setUrdu();
        if (!hasUrdu) await _setEnglish();
        if (!_speaking) await _speak(hasUrdu ? urdu : english);
        return true;
      }

      await _setEnglish();
      if (_speaking) return false;
      await _speak(english);
      if (_speaking) return true;
      if (await _setUrdu()) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!_speaking) await _speak(urdu);
      }
      return true;
    } finally {
      _signSpeaking = false;
      try {
        await _tts.setSpeechRate(0.47);
      } catch (_) {}
    }
  }

  /// Speaks a speed limit read from a sign by OCR. Same priority rules as
  /// [announceSign]: never talks over a hazard.
  Future<bool> announceSpeedLimit(
    LanguagePreference language, {
    required int limitKph,
  }) => announceSign(
    language,
    english: 'Speed limit $limitKph',
    urdu: 'رفتار کی حد $limitKph ہے',
  );

  Future<void> stop() => _tts.stop();
}

/// One hazard warning to speak.
class _HazardSpeech {
  const _HazardSpeech({
    required this.type,
    required this.language,
    this.range,
    this.etaSeconds,
    this.count = 1,
    this.roadside = false,
    this.urgent = false,
    this.crowd = false,
    this.unsureAnimal = false,
  });

  final bool unsureAnimal;
  final HazardType type;
  final LanguagePreference language;
  final HazardRange? range;
  final int? etaSeconds;
  final int count;
  final bool roadside;
  final bool urgent;
  final bool crowd;
}
