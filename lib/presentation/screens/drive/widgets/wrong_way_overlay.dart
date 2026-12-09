import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_colors.dart';

/// M6 FE-5: the wrong-way warning.
///
/// Until the driver taps it, it is a pulsing red panel covering at least 45%
/// of the screen (USE-3 asks for 40%) with English and Urdu text. After the
/// tap it shrinks to a compact banner that stays until the wrong-way
/// condition clears.
class WrongWayOverlay extends StatelessWidget {
  const WrongWayOverlay({
    super.key,
    required this.active,
    required this.acknowledged,
    required this.demo,
    required this.onAcknowledge,
  });

  /// Smallest share of the screen height the full warning covers.
  static const minHeightFraction = 0.45;

  final bool active;
  final bool acknowledged;
  final bool demo;
  final VoidCallback onAcknowledge;

  @override
  Widget build(BuildContext context) {
    if (!active) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      label: 'Wrong way. Stop safely and turn around.',
      child: acknowledged
          ? _CompactBanner(demo: demo)
          : _FullWarning(demo: demo, onAcknowledge: onAcknowledge),
    );
  }
}

class _FullWarning extends StatefulWidget {
  const _FullWarning({required this.demo, required this.onAcknowledge});

  final bool demo;
  final VoidCallback onAcknowledge;

  @override
  State<_FullWarning> createState() => _FullWarningState();
}

class _FullWarningState extends State<_FullWarning>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Align(
      alignment: Alignment.center,
      child: GestureDetector(
        onTap: widget.onAcknowledge,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) {
            final t = _pulse.value;
            return Container(
              key: const Key('wrong-way-full'),
              width: double.infinity,
              constraints: BoxConstraints(
                minHeight: height * WrongWayOverlay.minHeightFraction,
              ),
              margin: const EdgeInsets.symmetric(horizontal: 10),
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              decoration: BoxDecoration(
                color: Color.lerp(
                  const Color(0xF2B3121A),
                  const Color(0xF2E0202A),
                  t,
                ),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.55 + 0.45 * t),
                  width: 4,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.alert.withValues(alpha: 0.35 + 0.3 * t),
                    blurRadius: 40,
                    spreadRadius: 4,
                  ),
                ],
              ),
              child: child,
            );
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.demo) const _DemoChip(),
              const Icon(
                Icons.do_not_disturb_on_rounded,
                color: Colors.white,
                size: 92,
              ),
              const SizedBox(height: 10),
              Text(
                'WRONG WAY',
                textAlign: TextAlign.center,
                style: GoogleFonts.dmSans(
                  color: Colors.white,
                  fontSize: 44,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                  height: 1,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'غلط سمت',
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Vehicles ahead are coming toward you.\n'
                'Slow down, stop safely and turn around.',
                textAlign: TextAlign.center,
                style: GoogleFonts.dmSans(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: widget.onAcknowledge,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFFB3121A),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    'I understand',
                    style: GoogleFonts.dmSans(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactBanner extends StatelessWidget {
  const _CompactBanner({required this.demo});

  final bool demo;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: SafeArea(
        child: Container(
          key: const Key('wrong-way-banner'),
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 64, 12, 0),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xF2B3121A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white70, width: 2),
          ),
          child: Row(
            children: [
              const Icon(Icons.do_not_disturb_on_rounded,
                  color: Colors.white, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  demo
                      ? 'DEMO · Wrong way · turn around safely'
                      : 'Wrong way · turn around safely',
                  style: GoogleFonts.dmSans(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DemoChip extends StatelessWidget {
  const _DemoChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        'DEMO · not saved to trip history',
        style: GoogleFonts.dmSans(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
