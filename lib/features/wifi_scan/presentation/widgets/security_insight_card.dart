import 'package:flutter/material.dart';

import '../../../../core/common/widgets/luminous_border_card.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../domain/entities/scan_result.dart';
import '../../domain/entities/security_check.dart';

/// What this scan actually measured, in the words of the probes that measured
/// it, plus the DNS and Evil Twin verdicts at a glance.
///
/// Every line is traceable to one measurement: the headline counts the real
/// check results, the body is the checks' own detail strings, and a check that
/// could not run is shown neutrally rather than as a pass.
class SecurityInsightCard extends StatelessWidget {
  const SecurityInsightCard({
    super.key,
    required this.scanResult,
    required this.onViewReport,
  });

  final ScanResult scanResult;
  final VoidCallback onViewReport;

  @override
  Widget build(BuildContext context) {
    final score = scanResult.scoreValue;

    // Same three-band mapping as the score circle and the history rows. With
    // no score there is nothing to colour, so the card stays neutral — and a
    // score this network left inconclusive is never painted green.
    final accentColor = score == null
        ? AppColors.textSecondary
        : scanResult.score.isInconclusive
            ? AppColors.riskyAmber
            : AppColors.scoreColor(score);

    // Failures first — they are the part worth reading on the dashboard —
    // then the passes, then the readouts that are not verdicts at all.
    final measured = [
      ...scanResult.checks.where((c) => c.failed),
      ...scanResult.checks.where((c) => c.passed),
      ...scanResult.informationalChecks,
    ];
    final unavailableCount = scanResult.unavailableCount;

    return Column(
      children: [
        LuminousBorderCard(
          accentColor: accentColor,
          child: InkWell(
            onTap: onViewReport,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.shield_rounded, color: accentColor, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      AppStrings.dashboardInsightsTitle,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      // Counted from the real results, not a standing badge.
                      child: Text(
                        // Graded checks only: an informational readout is not
                        // something that can pass, so counting it in the
                        // denominator made "not running a VPN" look like a
                        // failed check.
                        AppStrings.checksPassed(
                          scanResult.passedCount,
                          scanResult.gradedCount,
                        ),
                        style:
                            Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: accentColor,
                                  fontWeight: FontWeight.w700,
                                ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                if (measured.isEmpty)
                  Text(
                    AppStrings.dashboardNoMeasurements,
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else
                  // The honest insight body: each check's own account of what
                  // it saw. Checks that could not run contribute no clause.
                  ...measured.map(
                    (check) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _MeasurementLine(check: check),
                    ),
                  ),

                if (unavailableCount > 0)
                  Text(
                    AppStrings.checksUnavailableCount(unavailableCount),
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),

                if (scanResult.score.isPartial) ...[
                  const SizedBox(height: 4),
                  Text(
                    AppStrings.scoreCoverage(
                      scanResult.score.measuredWeight,
                      scanResult.score.totalWeight,
                    ),
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                ],

                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      AppStrings.dashboardViewReport,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: accentColor,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        color: accentColor, size: 18),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _CheckRow(
                label: AppStrings.reportCheckDns,
                check: scanResult.checkOf(SecurityCheckKind.dns),
              ),
            ),
            const SizedBox(width: 10),
            // Evil Twin is a real heuristic now: it fails when the connected
            // SSID is advertised by more than one BSSID, and reports itself
            // unavailable where the radio cannot be read at all.
            Expanded(
              child: _CheckRow(
                label: AppStrings.reportCheckEvilTwin,
                check: scanResult.checkOf(SecurityCheckKind.evilTwin),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// One measured check: its name, and the sentence the probe wrote about it.
class _MeasurementLine extends StatelessWidget {
  const _MeasurementLine({required this.check});

  final SecurityCheck check;

  @override
  Widget build(BuildContext context) {
    // An informational readout is neutral: it is not a failure, and painting
    // it red turned "you are not running a VPN" into an alarm.
    final (color, icon) = switch (check.status) {
      SecurityCheckStatus.passed => (
          AppColors.safeGreen,
          Icons.check_rounded,
        ),
      SecurityCheckStatus.failed => (
          AppColors.dangerRed,
          Icons.priority_high_rounded,
        ),
      SecurityCheckStatus.unavailable || SecurityCheckStatus.informational => (
          AppColors.textSecondary,
          Icons.info_outline_rounded,
        ),
    };

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 6),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: Theme.of(context).textTheme.bodySmall,
              children: [
                TextSpan(
                  text: '${check.name}: ',
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
                TextSpan(text: check.detail),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A single check tile with all three real outcomes. An unmeasured check is
/// neutral grey — it is neither a green pass nor a red failure.
class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.label, required this.check});

  final String label;

  /// Null when the scan emitted no check of this kind at all, which is
  /// reported exactly like a check that could not be measured.
  final SecurityCheck? check;

  @override
  Widget build(BuildContext context) {
    final (color, icon, status) = switch (check?.status) {
      SecurityCheckStatus.passed => (
          AppColors.safeGreen,
          Icons.check_circle_rounded,
          AppStrings.checkPassed,
        ),
      SecurityCheckStatus.failed => (
          AppColors.dangerRed,
          Icons.cancel_rounded,
          AppStrings.checkFailed,
        ),
      SecurityCheckStatus.unavailable || null => (
          AppColors.textSecondary,
          Icons.help_outline_rounded,
          AppStrings.checkUnavailable,
        ),
      SecurityCheckStatus.informational => (
          AppColors.textSecondary,
          Icons.info_outline_rounded,
          check!.present == true
              ? AppStrings.checkInUse
              : check!.present == false
                  ? AppStrings.checkNotInUse
                  : AppStrings.checkStateUnknown,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.containerBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                ),
                Text(
                  status,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
