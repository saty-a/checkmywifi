import 'package:flutter/material.dart';

import '../../../../core/common/widgets/luminous_border_card.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../domain/entities/scan_result.dart';
import '../../domain/entities/security_check.dart';
import '../../domain/entities/security_verdict.dart';
import '../verdict_copy.dart';

/// What this scan actually measured, in the words of the probes that measured
/// it, plus the DNS and Evil Twin verdicts at a glance.
///
/// Every line is traceable to one measurement: the headline counts the real
/// check results, the body is the checks' own detail strings, and a check that
/// could not run is shown neutrally rather than as a pass. Each line and tile
/// takes its colour from the tone the verdict gives its check, the same rule
/// the report's cards use, so a warning is amber here too.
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
    // The verdict's colour, the same one the ring and the verdict card use,
    // so the card can never look green beside a "not secure" answer. A score
    // band would: it averages a WEP network up to "Safe".
    final verdict = scanResult.verdict;
    final accentColor = VerdictCopy.color(verdict.level);

    // Failures first — they are the part worth reading on the dashboard —
    // then the passes, then the readouts that are not verdicts at all.
    final measured = [
      ...scanResult.checks.where((c) => c.failed),
      ...scanResult.checks.where((c) => c.passed),
      ...scanResult.informationalChecks,
    ];

    // What could not run is split by who stopped it: this device's limits
    // say nothing about the network, while a network that blocks probes is
    // itself worth knowing. One mixed count blamed the phone for both. A
    // certificate check whose dates did not fit the clock is counted apart,
    // because the network can cause that, and a probe that went through a
    // VPN or over mobile data is neither: this Wi-Fi did not block it.
    final notMeasuredHere = scanResult.unmeasurableCount;
    final notConfirmed = scanResult.unconfirmedCount;
    final notOverWifi = scanResult.notOverWifiCount;
    final blockedByNetwork = scanResult.blockedCount;
    final measuredCount = scanResult.measuredCount;
    final countStyle = Theme.of(context)
        .textTheme
        .labelSmall
        ?.copyWith(color: AppColors.textSecondary);

    return Column(
      children: [
        LuminousBorderCard(
          accentColor: accentColor,
          child: InkWell(
            onTap: onViewReport,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A Wrap, not a Row with a Spacer: on a 360 dp phone the
                // title and "No check returned a result" do not fit on one
                // line, and the Row overflowed. The badge sits at the end of
                // the title's line when there is room and moves under it
                // when there is not. The full width lets spaceBetween push
                // it to the right edge, as the Spacer did.
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.shield_rounded,
                              color: accentColor, size: 18),
                          const SizedBox(width: 8),
                          // Flexible so a large text size wraps the title
                          // instead of cutting it off.
                          Flexible(
                            child: Text(
                              AppStrings.dashboardInsightsTitle,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        // Counted from the real results, not a standing
                        // badge.
                        child: Text(
                          // Passed out of measured: a check that could not
                          // run is neither a pass nor a failure, and an
                          // informational readout cannot pass at all, so
                          // counting either in the denominator read as
                          // failures that never happened.
                          measuredCount == 0
                              ? AppStrings.checksNoneMeasured
                              : AppStrings.checksPassed(
                                  scanResult.passedCount,
                                  measuredCount,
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
                      child: _MeasurementLine(
                        check: check,
                        tone: verdict.toneOf(check),
                      ),
                    ),
                  ),

                if (notMeasuredHere > 0)
                  Text(
                    AppStrings.checksNotMeasuredHere(notMeasuredHere),
                    style: countStyle,
                  ),

                if (notConfirmed > 0)
                  Text(
                    AppStrings.checksNotConfirmed(notConfirmed),
                    style: countStyle,
                  ),

                if (notOverWifi > 0)
                  Text(
                    AppStrings.checksNotOverWifi(notOverWifi),
                    style: countStyle,
                  ),

                if (blockedByNetwork > 0)
                  Text(
                    AppStrings.checksBlockedByNetwork(blockedByNetwork),
                    style: countStyle,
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
                verdict: verdict,
              ),
            ),
            const SizedBox(width: 10),
            // Evil Twin is a real heuristic: it fails on signals an attacker
            // produces and an ordinary dual-band or mesh network does not,
            // and reports itself unavailable where the radio cannot be read.
            Expanded(
              child: _CheckRow(
                label: AppStrings.reportCheckEvilTwin,
                check: scanResult.checkOf(SecurityCheckKind.evilTwin),
                verdict: verdict,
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
  const _MeasurementLine({required this.check, required this.tone});

  final SecurityCheck check;

  /// How the verdict reads this check. An informational readout is neutral:
  /// painting it red turned "you are not running a VPN" into an alarm. A
  /// pass the verdict still warns about — Enhanced Open — is amber, not a
  /// green tick beside a warning.
  final CheckTone tone;

  @override
  Widget build(BuildContext context) {
    final color = VerdictCopy.checkToneColor(tone);
    final icon = switch (tone) {
      CheckTone.good || CheckTone.partial => Icons.check_rounded,
      CheckTone.caution || CheckTone.critical => Icons.priority_high_rounded,
      CheckTone.neutral => Icons.info_outline_rounded,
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
/// neutral grey — it is neither a green pass nor a red failure. A failure is
/// red only when the verdict counts it as critical; a warning-level one,
/// such as DNS filtering, is amber, as it is on the report's card.
class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.label,
    required this.check,
    required this.verdict,
  });

  final String label;

  /// Null when the scan emitted no check of this kind at all, which is
  /// reported exactly like a check that could not be measured.
  final SecurityCheck? check;

  final SecurityVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final current = check;
    final color = VerdictCopy.checkToneColor(
        current == null ? CheckTone.neutral : verdict.toneOf(current));
    final (icon, status) = switch (current?.status) {
      SecurityCheckStatus.passed => (
          Icons.check_circle_rounded,
          AppStrings.checkPassed,
        ),
      SecurityCheckStatus.failed => (
          Icons.cancel_rounded,
          AppStrings.checkFailed,
        ),
      SecurityCheckStatus.unavailable || null => (
          Icons.help_outline_rounded,
          AppStrings.checkUnavailable,
        ),
      SecurityCheckStatus.informational => (
          Icons.info_outline_rounded,
          switch (current?.present) {
            true => AppStrings.checkInUse,
            false => AppStrings.checkNotInUse,
            null => AppStrings.checkStateUnknown,
          },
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
