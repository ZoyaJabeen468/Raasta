import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../data/services/sign_detector.dart';

/// Compact chip for the latest confirmed traffic sign (M3).
/// Fades in/out as [sign] changes; pass null to hide.
///
/// [textSign] is English sign text read by OCR ("SCHOOL AHEAD"); it is
/// shown when no model [sign] is.
class DriveSignCard extends StatelessWidget {
  const DriveSignCard({super.key, required this.sign, this.textSign});

  final SignDetection? sign;
  final TextSignReading? textSign;

  @override
  Widget build(BuildContext context) {
    final s = sign;
    final t = textSign;
    final Widget child;
    if (s != null) {
      final limit = s.ocrSpeedLimit;
      final ocr = s.ocrText;
      // Keyed by sighting so an OCR update refreshes in place.
      child = _SignChip(
        key: ValueKey(('sign', s.sign, s.at)),
        label: 'ROAD SIGN',
        title: limit != null ? 'Limit $limit' : s.sign.title,
        subtitle: ocr == null || ocr.isEmpty || ocr == '$limit' ? null : ocr,
        icon: s.sign.icon,
        tint: s.sign.color,
      );
    } else if (t != null) {
      final title = t.title;
      child = _SignChip(
        key: ValueKey(('text', t.at)),
        label: 'SIGN TEXT',
        title: title,
        subtitle: t.text == title.toUpperCase() ? null : '"${t.text}"',
        icon: t.icon,
        tint: t.color,
      );
    } else {
      child = const SizedBox.shrink(key: ValueKey('no_sign'));
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.92, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

class _SignChip extends StatelessWidget {
  const _SignChip({
    super.key,
    required this.label,
    required this.title,
    required this.icon,
    required this.tint,
    this.subtitle,
  });

  final String label;
  final String title;
  final String? subtitle;
  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final ocrLine = subtitle;

    return Semantics(
      liveRegion: true,
      label: 'Road sign: $title',
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
        decoration: BoxDecoration(
          color: const Color(0xE6101418),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tint.withValues(alpha: 0.7), width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: GoogleFonts.dmSans(
                      color: tint,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                  Text(
                    title,
                    style: GoogleFonts.sora(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (ocrLine != null)
                    Text(
                      ocrLine,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        color: Colors.white70,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
