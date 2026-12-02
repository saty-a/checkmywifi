import 'package:flutter/material.dart';

import '../../../../core/common/widgets/luminous_border_card.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../wifi_scan/domain/entities/security_check.dart';
import '../../domain/check_display_info.dart';

/// Bento-style card for a single security check result.
///
/// Renders every real outcome distinctly: a full pass is green, a pass that
/// earned only part of its weight is amber and says so, a measured failure is
/// red and carries its own remediation line, a probe that could not run is
/// neutral grey, and a readout that is not a verdict — "no VPN tunnel is
/// carrying traffic" — is grey too. Nothing but a measured full pass is green.
class CheckBentoCard extends StatelessWidget {
  const CheckBentoCard({super.key, required this.info});

  final CheckDisplayInfo info;

  @override
  Widget build(BuildContext context) {
    final color = switch (info.status) {
      SecurityCheckStatus.passed =>
        info.isPartialCredit ? AppColors.riskyAmber : AppColors.safeGreen,
      SecurityCheckStatus.failed => AppColors.dangerRed,
      SecurityCheckStatus.unavailable => AppColors.textSecondary,
      // Not running a VPN is not a fault in the network and carries no score
      // weight, so it is never painted as one.
      SecurityCheckStatus.informational => AppColors.textSecondary,
    };
    final guidance = info.guidance;

    return LuminousBorderCard(
      accentColor: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(info.icon, color: color, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  info.name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              Icon(info.statusIcon, color: color, size: 18),
            ],
          ),
          const SizedBox(height: 8),

          // The check's own account of what it observed. Real issuers, dates,
          // addresses and status codes live here, so it is given room to wrap.
          Text(
            info.detail,
            style: Theme.of(context).textTheme.bodySmall,
          ),

          // The one genuinely numeric measurement in the app, shown as a
          // number instead of being buried in the prose above.
          if (info.hasLatencyNumbers) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                _Chip(
                  label: AppStrings.latencyMs(info.latencyMs!),
                  color: color,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    AppStrings.latencyDetail(
                        info.minLatencyMs!, info.jitterMs!),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 10),
          Row(
            children: [
              _Chip(label: info.statusLabel, color: color),
              const SizedBox(width: 6),
              // The points this check actually contributed, computed by the
              // same function the score uses — so a graded pass cannot print
              // the full weight beside a badge it did not earn.
              Expanded(
                child: Text(
                  info.pointsLine,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
              ),
            ],
          ),

          // What the finding means and what to do about it. Only for a check
          // that failed or could not run — a pass needs no instruction.
          if (guidance != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                guidance,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: color,
                    ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}
