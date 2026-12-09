import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_palette.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/trip_record.dart';
import '../../../widgets/brand_buttons.dart';
import '../../../widgets/charts/score_ring.dart';
import '../../../widgets/confirm_dialog.dart';
import '../../../widgets/hazard_glyph.dart';

/// Post-drive summary shown in a bottom sheet.
///
/// Pops `true` for Save and `false` for a confirmed Discard. Closing it any
/// other way (swipe down, Back) pops null, which the caller treats as Save,
/// so a trip is never lost by accident.
class TripSummarySheet extends StatelessWidget {
  const TripSummarySheet({super.key, required this.trip});

  final TripRecord trip;

  Future<void> _discard(BuildContext context) async {
    final ok = await confirmAction(
      context,
      title: 'Discard this trip?',
      message: 'It will not be saved to your history. This cannot be undone.',
      confirmLabel: 'Discard',
      icon: Icons.delete_outline_rounded,
    );
    if (ok && context.mounted) Navigator.of(context).pop(false);
  }

  /// "No speeding" or "2× · 1m 10s over the limit".
  String get _overspeedLine {
    if (trip.overspeedCount == 0 && trip.overspeedSeconds == 0) {
      return 'No speeding';
    }
    final time = trip.overspeedSeconds > 0
        ? ' · ${Format.duration(trip.overspeedSeconds)}'
        : '';
    return 'Over the limit ${trip.overspeedCount}×$time';
  }

  Future<void> _share(BuildContext context) async {
    final hazards = trip.hazards.entries
        .where((e) => e.value > 0)
        .map((e) => '${e.key.label}: ${e.value}')
        .join(', ');

    final text = StringBuffer()
      ..writeln('RAASTA trip summary')
      ..writeln(Format.tripStamp(trip.startedAt))
      ..writeln('Safety score: ${trip.safetyScore}')
      ..writeln('Duration: ${Format.duration(trip.durationSeconds)}')
      ..writeln('Distance: ${Format.distance(trip.distanceMeters)}')
      ..writeln('Hazards: ${trip.hazardCount}')
      ..writeln('Top speed: ${trip.maxSpeedKph.round()} km/h')
      ..writeln('Speeding: $_overspeedLine');
    if (hazards.isNotEmpty) {
      text.writeln('Details: $hazards');
    }
    if (trip.signCount > 0) {
      final signs = trip.signs.entries
          .where((e) => e.value > 0)
          .map((e) => '${e.key}: ${e.value}')
          .join(', ');
      text.writeln('Road signs read: ${trip.signCount} ($signs)');
    }
    if (trip.speedWarnings.isNotEmpty) {
      text.writeln(
        'Speed warnings: ${trip.speedWarnings.length} '
        '(${trip.signLimitWarnings} against a sign limit), '
        '${Format.duration(trip.secondsOverLimit)} over the limit',
      );
    }
    text.writeln('\nKnow the road before you reach it.');

    await SharePlus.instance.share(ShareParams(text: text.toString()));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: p.border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Drive complete',
                style: GoogleFonts.sora(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                Format.tripStamp(trip.startedAt),
                style: GoogleFonts.dmSans(
                  fontSize: 13.5,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              ScoreRing(score: trip.safetyScore, size: 128),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: _Stat(
                      icon: Icons.schedule_rounded,
                      value: Format.duration(trip.durationSeconds),
                      label: 'Duration',
                    ),
                  ),
                  Expanded(
                    child: _Stat(
                      icon: Icons.straighten_rounded,
                      value: Format.distance(trip.distanceMeters),
                      label: 'Distance',
                      tint: AppColors.safe,
                    ),
                  ),
                  Expanded(
                    child: _Stat(
                      icon: Icons.warning_amber_rounded,
                      value: '${trip.hazardCount}',
                      label: 'Hazards',
                      tint: AppColors.amber,
                    ),
                  ),
                  Expanded(
                    child: _Stat(
                      icon: Icons.speed_rounded,
                      value: '${trip.maxSpeedKph.round()}',
                      label: 'Top km/h',
                      tint: AppColors.sky,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _HazardChip(
                icon: trip.overspeedCount == 0
                    ? Icons.check_circle_outline_rounded
                    : Icons.speed_rounded,
                color: trip.overspeedCount == 0
                    ? AppColors.safe
                    : AppColors.alert,
                label: _overspeedLine,
              ),
              if (trip.hazards.isNotEmpty) ...[
                const SizedBox(height: 20),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Hazards spotted',
                    style: GoogleFonts.dmSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in trip.hazards.entries)
                      if (entry.value > 0)
                        _HazardChip(
                          icon: entry.key.icon,
                          emoji: entry.key.emoji,
                          color: entry.key.color,
                          label: '${entry.key.label} · ${entry.value}',
                        ),
                  ],
                ),
              ],
              if (trip.signCount > 0) ...[
                const SizedBox(height: 20),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Road signs read',
                    style: GoogleFonts.dmSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in trip.signs.entries)
                      if (entry.value > 0)
                        _HazardChip(
                          icon: Icons.signpost_outlined,
                          color: AppColors.sky,
                          label: '${entry.key} · ${entry.value}',
                        ),
                  ],
                ),
              ],
              if (trip.speedWarnings.isNotEmpty) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Worst +${trip.worstOverKph.round()} km/h · limits: '
                    '${_limitsUsed(trip)}',
                    style: GoogleFonts.dmSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.alert,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () => _share(context),
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: const Text('Share summary'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  foregroundColor: p.brand,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _discard(context),
                      child: const Text('Discard'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: GradientButton(
                      label: 'Save trip',
                      height: 52,
                      onPressed: () => Navigator.of(context).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "60 (sign), 80 (sign), 60": the limit in force at each warning.
String _limitsUsed(TripRecord trip) => trip.speedWarnings
    .map((w) => w.limitFromSign ? '${w.limitKph} (sign)' : '${w.limitKph}')
    .join(', ');

class _Stat extends StatelessWidget {
  const _Stat({
    required this.icon,
    required this.value,
    required this.label,
    this.tint,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = tint ?? p.brand;

    return Column(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(height: 6),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.sora(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: GoogleFonts.dmSans(fontSize: 11.5, color: p.textSecondary),
        ),
      ],
    );
  }
}

class _HazardChip extends StatelessWidget {
  const _HazardChip({
    required this.icon,
    required this.color,
    required this.label,
    this.emoji,
  });

  final IconData icon;
  final String? emoji;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HazardGlyph(icon: icon, emoji: emoji, size: 15, color: color),
          const SizedBox(width: 7),
          Text(
            label,
            style: GoogleFonts.dmSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
