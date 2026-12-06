import 'package:flutter/material.dart';

import '../../../../core/common/widgets/luminous_border_card.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../wifi_scan/domain/wifi_capability_parser.dart';
import '../../domain/entities/scan_history_entry.dart';

/// Single row in the history list with luminous accent border.
///
/// Everything here is read back from what the scan actually recorded. A field
/// the device could not measure is rendered as unavailable, never filled in
/// with a plausible-looking default, and a row with no recorded score shows an
/// em dash in neutral grey rather than a red zero.
class HistoryListItem extends StatelessWidget {
  const HistoryListItem({super.key, required this.entry, this.onTap});

  final ScanHistoryEntry entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final score = entry.score;
    final color =
        score == null ? AppColors.textSecondary : AppColors.scoreColor(score);
    final label =
        score == null ? AppStrings.dashboardNotMeasured : AppColors.scoreLabel(score);
    final meta = _metaLine();

    final card = LuminousBorderCard(
      accentColor: color,
      child: Row(
        children: [
          // Network icon
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.wifi_rounded, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          // SSID + date + what the scan recorded about this network
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.ssid ?? AppStrings.dashboardUnknownNetwork,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${_formatDate(entry.timestamp)} · '
                  '${entry.securityType ?? AppStrings.historySecurityUnavailable}',
                  style: Theme.of(context).textTheme.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
                if (meta != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Score badge
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                score?.toString() ?? AppStrings.dashboardScorePlaceholder,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w800,
                      fontSize: 22,
                    ),
              ),
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: color,
                    ),
              ),
            ],
          ),
        ],
      ),
    );

    // No destination means no tap target: an inert GestureDetector swallowed
    // every tap on the row with nothing to show for it.
    if (onTap == null) return card;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: card,
    );
  }

  /// Joins only the fields this entry really recorded; returns null when it
  /// recorded none of them (an older-schema row).
  String? _metaLine() {
    final parts = <String>[
      if (entry.checksMeasured > 0)
        AppStrings.checksPassed(entry.checksPassed, entry.checksMeasured),
      if (entry.signalDbm != null)
        AppStrings.signalWithQuality(
            entry.signalDbm!, WifiCapabilityParser.signalQualityOf(entry.signalDbm!)),
      if (entry.channel != null && entry.band != null)
        AppStrings.channelOnBand(entry.channel!, entry.band!)
      else if (entry.band != null)
        entry.band!,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}
