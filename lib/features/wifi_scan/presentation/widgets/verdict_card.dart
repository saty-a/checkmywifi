import 'package:flutter/material.dart';

import '../../../../core/common/widgets/luminous_border_card.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../domain/entities/security_verdict.dart';
import '../verdict_copy.dart';

/// The direct answer to "is this Wi-Fi secure?", with the reasons behind it.
///
/// The headline comes from the verdict, never from the score band: a network
/// that intercepts TLS reads "not secure" here whatever its average is.
class VerdictCard extends StatelessWidget {
  const VerdictCard({
    super.key,
    required this.verdict,
    this.maxReasons = 4,
    this.onTap,
  });

  final SecurityVerdict verdict;

  /// How many reasons to list before the rest are left to the report.
  final int maxReasons;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final level = verdict.level;
    final color = VerdictCopy.color(level);
    final text = Theme.of(context).textTheme;
    final shown = verdict.reasons.take(maxReasons).toList(growable: false);
    // Chosen from the whole verdict, not the level: an unconfirmed answer has
    // more than one cause. "Nothing alarming was found" is untrue beside a
    // warning, and "a check could not run" is untrue when the checks ran but
    // went through a VPN or over another network instead of this Wi-Fi.
    final body = VerdictCopy.bodyFor(verdict);

    return Semantics(
      container: true,
      label: '${VerdictCopy.title(level)}. $body',
      child: LuminousBorderCard(
        accentColor: color,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(VerdictCopy.icon(level), color: color, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      VerdictCopy.title(level),
                      style: text.titleLarge?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(body, style: text.bodyMedium),
              if (verdict.mitigatedByVpn) ...[
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.vpn_lock_rounded,
                        color: AppColors.safeGreen, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        AppStrings.verdictVpnMitigation,
                        style: text.bodySmall
                            ?.copyWith(color: AppColors.safeGreen),
                      ),
                    ),
                  ],
                ),
              ],
              if (shown.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  AppStrings.verdictReasonsTitle,
                  style: text.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                ...shown.map((r) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _ReasonRow(reason: r),
                    )),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReasonRow extends StatelessWidget {
  const _ReasonRow({required this.reason});

  final VerdictReason reason;

  @override
  Widget build(BuildContext context) {
    final (title, advice) = VerdictCopy.reason(reason.code);
    final color = VerdictCopy.toneColor(reason.tone);
    final text = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(VerdictCopy.toneIcon(reason.tone), color: color, size: 16),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: text.bodyMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(advice, style: text.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

/// A compact pill for lists: the verdict in one word, in its colour.
class VerdictChip extends StatelessWidget {
  const VerdictChip({super.key, required this.level});

  final VerdictLevel level;

  @override
  Widget build(BuildContext context) {
    final color = VerdictCopy.color(level);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(VerdictCopy.icon(level), color: color, size: 14),
          const SizedBox(width: 6),
          Text(
            VerdictCopy.chip(level),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}
