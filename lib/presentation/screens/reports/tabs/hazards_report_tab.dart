import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_palette.dart';
import '../../../../data/models/report_data.dart';
import '../../../widgets/app_card.dart';
import '../../../widgets/raasta_nav_bar.dart';
import '../../../widgets/insight_row.dart';
import '../widgets/report_empty.dart';

class HazardsReportTab extends StatelessWidget {
  const HazardsReportTab({
    super.key,
    required this.report,
    required this.hasTrips,
  });

  final HazardReport report;
  final bool hasTrips;

  @override
  Widget build(BuildContext context) {
    if (!hasTrips) {
      return const ReportEmpty(
        title: 'No saved drives',
        message: 'Save a drive from Home to see hazard totals.',
      );
    }

    if (report.isEmpty) {
      return const ReportEmpty(
        title: 'No hazards logged',
        message: 'RAASTA will list detections from saved drives.',
        icon: Icons.verified_outlined,
        celebrate: true,
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, RaastaNavBar.contentInset),
      children: [
        const SectionLabel('Detections'),
        _ShareCard(report: report),
        const SizedBox(height: 16),
        const SectionLabel('Analysis'),
        AppCard(
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            children: [
              InsightRow(
                icon: Icons.calendar_month_outlined,
                label: 'Detected this month',
                value: '${report.thisMonth}',
                tint: AppColors.teal,
              ),
              InsightRow(
                icon: Icons.functions_outlined,
                label: 'Average per trip',
                value: report.avgPerTrip.toStringAsFixed(1),
                tint: AppColors.teal,
              ),
              InsightRow(
                icon: Icons.nightlight_outlined,
                label: 'Riskiest time of day',
                value: report.worstDayPart?.label ?? '—',
                tint: AppColors.amber,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ShareCard extends StatelessWidget {
  const _ShareCard({required this.report});

  final HazardReport report;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return AppCard(
      radius: 14,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
      child: Column(
        children: [
          for (final entry in report.breakdown)
            Padding(
              padding: const EdgeInsets.only(bottom: 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(entry.key.icon, size: 15, color: entry.key.color),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          entry.key.label,
                          style: GoogleFonts.dmSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '${entry.value}',
                        style: GoogleFonts.sora(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 38,
                        child: Text(
                          '${((entry.value / report.total) * 100).round()}%',
                          textAlign: TextAlign.right,
                          style: GoogleFonts.dmSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: entry.value / report.total),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, _) => LinearProgressIndicator(
                        value: t,
                        minHeight: 5,
                        backgroundColor: p.surfaceAlt,
                        valueColor: AlwaysStoppedAnimation(entry.key.color),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
