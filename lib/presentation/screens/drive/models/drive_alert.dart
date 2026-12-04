import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../data/models/hazard_event.dart';
import '../../../../data/models/hazard_type.dart';
import '../../../../data/models/sign_detection.dart';

/// One in-drive notification (hazard, overspeed, sign, or wrong-way).
class DriveAlert {
  const DriveAlert({
    required this.id,
    required this.kind,
    required this.at,
    this.event,
    this.sign,
    this.speedKph,
    this.speedLimitKph,
  });

  final String id;
  final DriveAlertKind kind;
  final DateTime at;
  final HazardEvent? event;
  final SignDetection? sign;
  final double? speedKph;
  final int? speedLimitKph;

  factory DriveAlert.hazard(HazardEvent event) {
    return DriveAlert(
      id: '${event.type.name}_${event.at.microsecondsSinceEpoch}',
      kind: DriveAlertKind.hazard,
      at: event.at,
      event: event,
    );
  }

  factory DriveAlert.overspeed({
    required double speedKph,
    required int limitKph,
  }) {
    final now = DateTime.now();
    return DriveAlert(
      id: 'overspeed_${now.microsecondsSinceEpoch}',
      kind: DriveAlertKind.overspeed,
      at: now,
      speedKph: speedKph,
      speedLimitKph: limitKph,
    );
  }

  factory DriveAlert.sign(SignDetection detection) {
    final meaning = detection.ocrTitle ?? detection.sign.name;
    return DriveAlert(
      id: 'sign_${detection.at.microsecondsSinceEpoch}_$meaning',
      kind: DriveAlertKind.sign,
      at: detection.at,
      sign: detection,
      speedLimitKph: detection.ocrSpeedLimit,
    );
  }

  /// Higher = shown first / can interrupt a lower-priority active alert.
  int get priority {
    if (kind == DriveAlertKind.overspeed) return 20;
    if (kind == DriveAlertKind.sign) return 45;
    final type = event?.type;
    if (type == null) return 0;
    // A close person / animal on the road beats any other hazard card.
    if (event!.urgent) return 98;
    return switch (type) {
      HazardType.wrongWay => 100,
      HazardType.person => 95,
      HazardType.cow ||
      HazardType.buffalo ||
      HazardType.dog ||
      HazardType.cat ||
      HazardType.horse ||
      HazardType.donkey ||
      HazardType.goat ||
      HazardType.animal => 90,
      HazardType.speedBump => 75,
      HazardType.pothole => 70,
      HazardType.roadSign => 50,
      HazardType.crack => 35,
    };
  }

  String get severityLabel {
    if (kind == DriveAlertKind.overspeed) return 'WARNING';
    if (kind == DriveAlertKind.sign) {
      final title = sign?.ocrTitle ?? sign?.sign.title ?? '';
      if (sign?.ocrSpeedLimit != null || title.startsWith('Limit')) {
        return 'LIMIT';
      }
      if (title == 'Stop' || title == 'No entry') return 'STOP';
      return 'SIGN';
    }
    final type = event?.type;
    if (event?.fromMemory == true) return 'SAVED HAZARD';
    if (type == HazardType.wrongWay) return 'DANGER';
    if (event?.urgent == true) return 'DANGER';
    if (event?.crowd == true) return 'CROWD';
    if (event?.roadside == true) return 'ROADSIDE';
    if (type != null && type.isLifeHazard) return 'WATCH';
    if (type == HazardType.speedBump) return 'SLOW';
    if (type == HazardType.crack) return 'NOTE';
    return 'CAUTION';
  }

  IconData get icon {
    if (kind == DriveAlertKind.overspeed) {
      return Icons.speed_rounded;
    }
    if (kind == DriveAlertKind.sign) {
      return sign?.sign.icon ?? Icons.traffic_rounded;
    }
    return event!.type.icon;
  }

  /// Animal emoji for hazard alerts; null for everything else.
  String? get emoji {
    if (kind != DriveAlertKind.hazard || event == null) return null;
    final e = event!;
    if (e.unsureAnimal && e.type.emoji != null) {
      return HazardType.unsureAnimalEmoji;
    }
    return e.type.emoji;
  }

  Color get tint {
    if (kind == DriveAlertKind.overspeed) return AppColors.alert;
    if (kind == DriveAlertKind.sign) {
      return sign?.sign.color ?? AppColors.amber;
    }
    final type = event!.type;
    if (type == HazardType.wrongWay) return AppColors.alert;
    if (event!.urgent) return AppColors.alert;
    return type.color;
  }

  String get title {
    if (kind == DriveAlertKind.overspeed) {
      return 'Overspeed';
    }
    if (kind == DriveAlertKind.sign) {
      final d = sign;
      if (d == null) return 'Traffic sign';
      return d.ocrTitle ??
          (d.ocrSpeedLimit != null ? 'Limit ${d.ocrSpeedLimit}' : d.sign.title);
    }
    if (event!.unsureAnimal && event!.type.emoji != null) return 'Animal';
    return event!.type.label;
  }

  String get subtitle {
    if (kind == DriveAlertKind.overspeed) {
      final spd = speedKph?.round() ?? 0;
      final lim = speedLimitKph ?? 60;
      return 'You are at $spd km/h · limit $lim. Slow down.';
    }
    if (kind == DriveAlertKind.sign) {
      final d = sign;
      if (d == null) return 'Traffic sign detected.';
      final spoken = d.ocrEnglish;
      if (spoken != null &&
          spoken.isNotEmpty &&
          spoken != 'Traffic sign ahead') {
        return spoken;
      }
      if (d.ocrSpeedLimit != null) {
        return 'Speed limit ${d.ocrSpeedLimit} km/h.';
      }
      return 'Traffic sign detected.';
    }
    return event!.bannerLine;
  }

  String? get metaLine {
    if (kind == DriveAlertKind.sign) {
      final d = sign;
      if (d == null) return null;
      final pct = (d.confidence * 100).clamp(0, 99).round();
      final ocr = d.ocrText;
      if (ocr != null && ocr.isNotEmpty) return '$pct% · $ocr';
      return '$pct% confidence';
    }
    if (kind != DriveAlertKind.hazard || event == null) return null;
    if (event!.fromMemory) {
      final m = event!.distanceMeters?.round();
      final eta = event!.etaSeconds;
      return [
        'From earlier drive',
        if (m != null) '$m m',
        if (eta != null) '~${eta}s',
      ].join(' · ');
    }
    final pct = (event!.confidence * 100).clamp(0, 99).round();
    final band = event!.range?.shortLabel;
    final eta = event!.etaSeconds;
    if (band != null && eta != null) {
      return '$pct% · $band · ~${eta}s';
    }
    if (band != null) return '$pct% · $band';
    return '$pct% confidence';
  }
}

enum DriveAlertKind { hazard, overspeed, sign }
