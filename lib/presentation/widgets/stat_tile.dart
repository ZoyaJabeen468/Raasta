import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_palette.dart';
import 'app_card.dart';

/// Icon + value + label block used in the dashboard stat grids.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.accent,
    this.compact = false,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color? accent;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tint = accent ?? p.brand;

    return AppCard(
      radius: compact ? 14 : 18,
      padding: EdgeInsets.all(compact ? 12 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: compact ? 30 : 36,
            height: compact ? 30 : 36,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: compact ? 16 : 19, color: tint),
          ),
          SizedBox(height: compact ? 10 : 14),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.sora(
              fontSize: compact ? 17 : 21,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.dmSans(fontSize: 12.5, color: p.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// One item in a [StatGrid].
class StatItem {
  const StatItem({
    required this.icon,
    required this.value,
    required this.label,
    this.accent,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color? accent;
}

/// Compact card that shows stats two per row, divided by hairlines.
/// Used in Reports so totals read as one block instead of many big boxes.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.items});

  final List<StatItem> items;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return AppCard(
      radius: 14,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        children: [
          for (var r = 0; r < items.length; r += 2) ...[
            if (r > 0) Divider(color: p.border, height: 16),
            Row(
              children: [
                Expanded(child: _StatCell(item: items[r])),
                const SizedBox(width: 12),
                Expanded(
                  child: r + 1 < items.length
                      ? _StatCell(item: items[r + 1])
                      : const SizedBox(),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.item});

  final StatItem item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Row(
      children: [
        Icon(item.icon, size: 16, color: item.accent ?? p.brand),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.dmSans(
                  fontSize: 10.5,
                  color: p.textSecondary,
                ),
              ),
              Text(
                item.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.sora(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
