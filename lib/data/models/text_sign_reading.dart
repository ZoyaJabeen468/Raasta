import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/sign_phrases.dart';

export '../../core/utils/sign_phrases.dart' show SignPhrase, SignPhraseKind;

/// English text read from a road sign by OCR and confirmed (M3).
///
/// Either [phrase] is set (a known road-sign phrase such as "SCHOOL AHEAD")
/// or [speedLimit] is (a text board such as "SPEED LIMIT 60").
class TextSignReading {
  const TextSignReading({
    required this.text,
    required this.at,
    this.phrase,
    this.speedLimit,
    this.urdu = false,
  });

  /// OCR text the phrase was found in (cleaned uppercase English, or the
  /// Urdu line as read).
  final String text;
  final DateTime at;
  final SignPhrase? phrase;
  final int? speedLimit;

  /// True when the text was read in Urdu (Tesseract), false for English.
  final bool urdu;

  String get title {
    final limit = speedLimit;
    if (limit != null) return 'Limit $limit';
    return phrase?.title ?? text;
  }

  IconData get icon {
    if (speedLimit != null) return Icons.speed_rounded;
    return switch (phrase?.kind) {
      SignPhraseKind.regulatory => Icons.block_rounded,
      SignPhraseKind.warning => Icons.warning_amber_rounded,
      _ => Icons.info_outline_rounded,
    };
  }

  Color get color {
    if (speedLimit != null) return AppColors.amber;
    return switch (phrase?.kind) {
      SignPhraseKind.regulatory => AppColors.alert,
      SignPhraseKind.warning => AppColors.amber,
      _ => AppColors.sky,
    };
  }
}
