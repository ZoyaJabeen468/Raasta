import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/speed_band.dart';

/// Compact glass HUD over the viewfinder: speed, limit, trip metrics.
class DriveHud extends StatelessWidget {
  const DriveHud({
    super.key,
    required this.speedKph,
    required this.speedLimitKph,
    required this.band,
    required this.elapsedSeconds,
    required this.distanceMeters,
    required this.hazardCount,
    this.usingGps = true,
    this.arming = false,
    this.compact = false,
    this.onStartNow,
    this.limitFromSign = false,
    this.gpsWeak = false,
    this.speedDemo = false,
    this.overspeedSeconds,
  });

  final double speedKph;
  final int speedLimitKph;
  final SpeedBand band;
  final int elapsedSeconds;
  final double distanceMeters;
  final int hazardCount;
  final bool usingGps;
  final bool arming;
  final bool compact;
  final VoidCallback? onStartNow;

  /// M4: the limit was read from a road sign (else the road-type default).
  final bool limitFromSign;

  /// M4: no good GPS fix recently; speeding checks are paused.
  final bool gpsWeak;

  /// M4: Settings → Speed demo is driving the speed.
  final bool speedDemo;

  /// M4: seconds into the current speeding episode, or null.
  final int? overspeedSeconds;

  @override
  Widget build(BuildContext context) {
    final pad = compact ? 12.0 : 14.0;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(pad, pad, pad, compact ? 10 : 12),
      decoration: BoxDecoration(
        color: const Color(0xCC12171C),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.mint.withValues(alpha: 0.22)),
      ),
      child: Column(
        children: [
          _SpeedRow(
            speedKph: speedKph,
            speedLimitKph: speedLimitKph,
            band: band,
            compact: compact,
            limitFromSign: limitFromSign,
          ),
          SizedBox(height: compact ? 8 : 10),
          if (arming)
            _ArmingRow(compact: compact, onStartNow: onStartNow)
          else
            Text(
              _statusLine(),
              style: GoogleFonts.dmSans(
                color: gpsWeak ? AppColors.amber : Colors.white60,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          SizedBox(height: compact ? 10 : 12),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          SizedBox(height: compact ? 10 : 12),
          Row(
            children: [
              Expanded(
                child: _Metric(
                  icon: Icons.schedule_outlined,
                  label: 'Time',
                  value: Format.duration(elapsedSeconds),
                  compact: compact,
                ),
              ),
              _VertRule(),
              Expanded(
                child: _Metric(
                  icon: Icons.straighten_outlined,
                  label: 'Distance',
                  value: Format.distance(distanceMeters),
                  compact: compact,
                ),
              ),
              _VertRule(),
              Expanded(
                child: _Metric(
                  icon: Icons.warning_amber_outlined,
                  label: 'Hazards',
                  value: '$hazardCount',
                  tint: hazardCount > 0 ? AppColors.amber : null,
                  compact: compact,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _statusLine() {
    final source = limitFromSign ? 'sign limit' : 'default limit';
    if (speedDemo) return 'Speed demo · simulated · $source';
    if (!usingGps) return 'Simulated speed · enable location for GPS';
    if (gpsWeak) return 'GPS weak · speed checks paused';
    final over = overspeedSeconds;
    if (over != null) return 'Over limit · ${over}s · $source';
    return '${_bandLabel(band)} · $source';
  }

  String _bandLabel(SpeedBand band) {
    return switch (band) {
      SpeedBand.safe => 'Within limit',
      SpeedBand.caution => 'Near limit',
      SpeedBand.over => 'Over limit',
    };
  }
}

class _SpeedRow extends StatelessWidget {
  const _SpeedRow({
    required this.speedKph,
    required this.speedLimitKph,
    required this.band,
    required this.compact,
    this.limitFromSign = false,
  });

  final double speedKph;
  final int speedLimitKph;
  final SpeedBand band;
  final bool compact;
  final bool limitFromSign;

  @override
  Widget build(BuildContext context) {
    final tint = band.color;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '${speedKph.round()}',
          style: GoogleFonts.sora(
            color: tint,
            fontSize: compact ? 34 : 42,
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 6),
          child: Text(
            'km/h',
            style: GoogleFonts.dmSans(
              color: tint.withValues(alpha: 0.85),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (limitFromSign) ...[
                    const Icon(
                      Icons.signpost_outlined,
                      size: 11,
                      color: AppColors.amber,
                    ),
                    const SizedBox(width: 3),
                  ],
                  Text(
                    limitFromSign ? 'SIGN' : 'LIMIT',
                    style: GoogleFonts.dmSans(
                      color: limitFromSign ? AppColors.amber : Colors.white54,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '$speedLimitKph',
                style: GoogleFonts.sora(
                  color: Colors.white,
                  fontSize: compact ? 16 : 18,
                  fontWeight: FontWeight.w700,
                  height: 1,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ArmingRow extends StatelessWidget {
  const _ArmingRow({required this.compact, this.onStartNow});

  final bool compact;
  final VoidCallback? onStartNow;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          compact
              ? 'Scanning · tap Start below'
              : 'Scanning · trip starts above ${DriveHudConstants.tripStartHint} km/h',
          textAlign: TextAlign.center,
          style: GoogleFonts.dmSans(
            color: Colors.white60,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (onStartNow != null) ...[
          const SizedBox(height: 10),
          GestureDetector(
            onTap: onStartNow,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.teal,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Start trip now',
                style: GoogleFonts.dmSans(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Shared constants referenced by the HUD subtitle without importing provider.
abstract final class DriveHudConstants {
  static const tripStartHint = 5;
}

class _VertRule extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 28,
      color: Colors.white.withValues(alpha: 0.08),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    this.tint,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? tint;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = tint ?? Colors.white;

    return Column(
      children: [
        Icon(icon, size: compact ? 14 : 15, color: color.withValues(alpha: 0.75)),
        SizedBox(height: compact ? 3 : 4),
        Text(
          value,
          style: GoogleFonts.sora(
            color: color,
            fontSize: compact ? 13 : 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          label,
          style: GoogleFonts.dmSans(
            color: Colors.white54,
            fontSize: 10.5,
          ),
        ),
      ],
    );
  }
}
