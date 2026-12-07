import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Visual speed band for the drive HUD (Module 4 FE-6).
enum SpeedBand {
  /// Comfortably under the limit.
  safe,

  /// Close to the limit (from `cautionRatio` of it) — yellow caution.
  caution,

  /// Over the posted / default limit — red.
  over;

  /// [cautionRatio]: share of the limit where the HUD turns yellow
  /// (M4 `SpeedConfig.cautionRatio`).
  static SpeedBand from({
    required double speedKph,
    required double limitKph,
    double cautionRatio = 0.9,
  }) {
    if (speedKph > limitKph) return SpeedBand.over;
    if (speedKph >= limitKph * cautionRatio) return SpeedBand.caution;
    return SpeedBand.safe;
  }

  Color get color {
    switch (this) {
      case SpeedBand.safe:
        return AppColors.safe;
      case SpeedBand.caution:
        return AppColors.amber;
      case SpeedBand.over:
        return AppColors.alert;
    }
  }
}
