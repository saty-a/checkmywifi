import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/common/widgets/gradient_button.dart';
import '../../../../core/common/widgets/score_circle_widget.dart';
import '../../../../core/config/injection_modules/service_locator.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../history/presentation/history_time_format.dart';
import '../../../wifi_scan/domain/entities/scan_permission.dart';
import '../../../wifi_scan/domain/entities/scan_result.dart';
import '../../../wifi_scan/domain/entities/security_check.dart';
import '../../../wifi_scan/presentation/bloc/wifi_scan_bloc.dart';
import '../../../wifi_scan/presentation/verdict_copy.dart';
import '../../../wifi_scan/presentation/widgets/permission_notice.dart';
import '../../../wifi_scan/presentation/widgets/verdict_card.dart';
import '../../domain/check_display_info.dart';
import '../bloc/security_report_bloc.dart';
import '../widgets/check_bento_card.dart';
import '../widgets/network_facts_card.dart';

/// The Reports tab.
///
/// The report is built from the live result held by the shell-scoped
/// [WifiScanBloc], not from a route `extra`: tab taps carry no extra, which is
/// why this screen used to show its empty state seconds after a successful
/// scan. [SecurityReportBloc] keeps the last result that arrived, so a rescan
/// started from this page can run in place without blanking the report.
class SecurityReportPage extends StatelessWidget {
  const SecurityReportPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => sl<SecurityReportBloc>(),
      child: const _SecurityReportView(),
    );
  }
}

class _SecurityReportView extends StatefulWidget {
  const _SecurityReportView();

  @override
  State<_SecurityReportView> createState() => _SecurityReportViewState();
}

class _SecurityReportViewState extends State<_SecurityReportView> {
  @override
  void initState() {
    super.initState();
    // This page is mounted fresh on every tab tap while the scan bloc survives
    // in the shell, so a scan that finished before the page existed is read
    // here rather than waited for.
    final scanState = context.read<WifiScanBloc>().state;
    if (scanState is WifiScanSuccess) {
      context
          .read<SecurityReportBloc>()
          .add(SecurityReportLoaded(scanState.result));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: BlocListener<WifiScanBloc, WifiScanState>(
          listener: (context, state) {
            if (state is WifiScanSuccess) {
              context
                  .read<SecurityReportBloc>()
                  .add(SecurityReportLoaded(state.result));
            } else if (state is WifiScanFailure) {
              context
                  .read<SecurityReportBloc>()
                  .add(const SecurityReportCleared());
            }
          },
          child: BlocBuilder<WifiScanBloc, WifiScanState>(
            builder: (context, scanState) =>
                BlocBuilder<SecurityReportBloc, SecurityReportState>(
              builder: (context, reportState) => switch (reportState) {
                SecurityReportInitial() => _PlaceholderView(
                    scanState: scanState,
                  ),
                // A failed rescan leaves no verdict to show: the phone may
                // have left the network the last report was about. Checked
                // here too, for the frame before the report is cleared.
                SecurityReportReady() when scanState is WifiScanFailure =>
                  _PlaceholderView(scanState: scanState),
                SecurityReportReady(:final result) => _ReportView(
                    result: result,
                    scanState: scanState,
                  ),
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Everything that can be on screen before a result exists, stated as the real
/// state of the scan rather than as a single generic "no data" screen.
class _PlaceholderView extends StatelessWidget {
  const _PlaceholderView({required this.scanState});

  final WifiScanState scanState;

  @override
  Widget build(BuildContext context) {
    return switch (scanState) {
      WifiScanInitial() => _StatusView(
          icon: Icons.analytics_outlined,
          color: AppColors.textSecondary,
          title: AppStrings.reportEmptyTitle,
          body: AppStrings.reportEmptyBody,
          action: _RescanButton(isScanning: false),
        ),
      // A result has been emitted but the report bloc has not processed the
      // event yet; this is the single frame in between.
      WifiScanInProgress() || WifiScanSuccess() => const _StatusView(
          icon: Icons.wifi_find_rounded,
          color: AppColors.primaryLight,
          title: AppStrings.dashboardScanning,
          body: AppStrings.reportScanningBody,
          showProgress: true,
        ),
      // A denied permission narrows a scan rather than failing it, so the only
      // failure left here is a real one. When the permission is also short,
      // the notice below offers the prompt — this tab used to offer a rescan
      // that could never prompt and so returned the identical screen forever.
      WifiScanFailure(:final message, :final permission) => _StatusView(
          icon: Icons.error_outline_rounded,
          color: AppColors.dangerRed,
          title: AppStrings.dashboardScanFailedTitle,
          body: message,
          action: _RescanButton(isScanning: false),
          permission: permission,
        ),
    };
  }
}

class _StatusView extends StatelessWidget {
  const _StatusView({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    this.action,
    this.showProgress = false,
    this.permission,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final Widget? action;
  final bool showProgress;

  /// When present and not granted, the notice below offers the real system
  /// prompt through the shared bloc.
  final ScanPermission? permission;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showProgress)
              SizedBox(
                width: 36,
                height: 36,
                child: CircularProgressIndicator(strokeWidth: 3, color: color),
              )
            else
              Icon(icon, color: color, size: 56),
            const SizedBox(height: 16),
            Text(
              title,
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[
              const SizedBox(height: 20),
              action!,
            ],
            if (permission != null && !permission!.granted) ...[
              const SizedBox(height: 20),
              PermissionNotice(
                permission: permission!,
                // A status view never sits beside a result.
                scanRan: false,
                onGrantPermission: () => context
                    .read<WifiScanBloc>()
                    .add(const WifiScanPermissionRequested()),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReportView extends StatelessWidget {
  const _ReportView({required this.result, required this.scanState});

  final ScanResult result;
  final WifiScanState scanState;

  @override
  Widget build(BuildContext context) {
    // Each card is read through the verdict, so its colour and advice agree
    // with the answer at the top of the page.
    final checks = [
      for (final check in result.checks)
        CheckDisplayInfo.fromCheck(
          check,
          verdict: result.verdict,
          tier: result.wifiInfo.securityTier,
        ),
    ];
    final isScanning = scanState is WifiScanInProgress;

    // The scan succeeded but could not be written to history. A failed scan
    // never reaches this view.
    final notice = switch (scanState) {
      WifiScanSuccess(:final historyWarning) => historyWarning,
      WifiScanInitial() || WifiScanInProgress() || WifiScanFailure() => null,
    };

    // The permission shortfall is its own banner with its own prompt, so the
    // Reports tab can grant what the radio read needs without going Home.
    final permission = switch (scanState) {
      WifiScanSuccess(:final permission) => permission,
      WifiScanInitial() || WifiScanInProgress() || WifiScanFailure() => null,
    };

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.reportTitle,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  AppStrings.measuredAt(HistoryTimeFormat.full(
                    result.timestamp,
                    MaterialLocalizations.of(context),
                    alwaysUse24HourFormat:
                        MediaQuery.alwaysUse24HourFormatOf(context),
                  )),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 20),

                // The answer comes first: secure, caution, not secure or
                // "can't tell". The score below is supporting detail, and it
                // takes the verdict's colour so the two never disagree.
                VerdictCard(verdict: result.verdict, maxReasons: 8),
                const SizedBox(height: 20),

                // Score summary — the circle is only coloured and numbered
                // when a score exists. Nothing measurable means no number.
                Row(
                  children: [
                    if (result.scoreValue != null)
                      ScoreCircleWidget(
                        score: result.scoreValue!,
                        size: 100,
                        strokeWidth: 10,
                        color: VerdictCopy.color(result.verdict.level),
                      )
                    else
                      const _UnscoredCircle(size: 100),
                    const SizedBox(width: 20),
                    Expanded(child: _NetworkHeader(result: result)),
                  ],
                ),
                const SizedBox(height: 16),

                ScoreBasis(result: result),

                if (notice != null) ...[
                  const SizedBox(height: 16),
                  _NoticeBanner(message: notice),
                ],

                if (permission != null && !permission.granted) ...[
                  const SizedBox(height: 16),
                  PermissionNotice(
                    permission: permission,
                    onGrantPermission: () => context
                        .read<WifiScanBloc>()
                        .add(const WifiScanPermissionRequested()),
                  ),
                ],
                const SizedBox(height: 24),

                Text(
                  AppStrings.reportNetworkSection,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                NetworkFactsCard(wifiInfo: result.wifiInfo),
                const SizedBox(height: 24),

                Text(
                  AppStrings.reportChecksSection,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),

        // Bento grid
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          sliver: SliverList.separated(
            itemCount: checks.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) => CheckBentoCard(info: checks[i]),
          ),
        ),

        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
            child: _RescanButton(isScanning: isScanning),
          ),
        ),
      ],
    );
  }
}

/// The network the report is about, plus two badges that are both computed
/// from the result: how many measured checks passed, in the verdict's colour,
/// and the real VPN-tunnel readout.
class _NetworkHeader extends StatelessWidget {
  const _NetworkHeader({required this.result});

  final ScanResult result;

  @override
  Widget build(BuildContext context) {
    final wifiInfo = result.wifiInfo;
    // The data layer leaves the SSID null when the OS will not disclose it, so
    // the fallback copy is chosen here rather than persisted as if it were a
    // network name.
    final ssid = wifiInfo.ssid ?? AppStrings.dashboardUnknownNetwork;
    final security = wifiInfo.securityType ??
        wifiInfo.securityUnavailableReason ??
        AppStrings.dashboardUnavailable;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          ssid,
          style: Theme.of(context)
              .textTheme
              .titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          security,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _Badge(
              // Passed out of measured: a check that could not run is neither
              // a pass nor a failure, and an informational readout cannot
              // pass at all.
              label: result.measuredCount == 0
                  ? AppStrings.checksNoneMeasured
                  : AppStrings.checksPassed(
                      result.passedCount, result.measuredCount),
              // The verdict's colour, not "green unless something failed":
              // that painted a network whose every probe was blocked green,
              // and a slow but secure one red.
              color: VerdictCopy.color(result.verdict.level),
            ),
            _VpnBadge(check: result.checkOf(SecurityCheckKind.vpn)),
          ],
        ),
      ],
    );
  }
}

/// The VPN badge that replaced the permanent green "Secure Auth Enabled"
/// label: it reports what `NetworkInterface.list()` actually found.
class _VpnBadge extends StatelessWidget {
  const _VpnBadge({required this.check});

  final SecurityCheck? check;

  @override
  Widget build(BuildContext context) {
    // Read from what the interface list actually showed, not from a pass/fail
    // the check deliberately does not have.
    final (label, color) = switch (check?.present) {
      true => (AppStrings.reportVpnActive, AppColors.safeGreen),
      false => (AppStrings.reportVpnInactive, AppColors.textSecondary),
      null => (AppStrings.reportVpnUnknown, AppColors.textSecondary),
    };
    return _Badge(label: label, color: color);
  }
}

/// What the score was computed from: the coverage, the kinds that were
/// counted as zero, did not use this Wi-Fi, or could not be measured here,
/// and the one-line description of the method. No band word: whether the
/// network is secure is the verdict's to say.
@visibleForTesting
class ScoreBasis extends StatelessWidget {
  const ScoreBasis({super.key, required this.result});

  /// The whole result, not just its score: the score lists a probe that
  /// went another way among the unmeasured kinds, and only the checks say
  /// which ones did.
  final ScanResult result;

  /// The lines in display order.
  static List<String> linesFor(ScanResult result) {
    final score = result.score;
    String names(Iterable<SecurityCheckKind> kinds) =>
        kinds.map(CheckDisplayInfo.nameOf).join(', ');

    // Probes that went through a VPN or over another network ran, so they
    // get a line of their own: "could not be measured" would be untrue, and
    // "blocked" or "counted as zero" more so. Only kinds the score really
    // left out are named.
    final offWifi = [
      for (final check in result.checks)
        if (check.unavailable &&
            check.cause == UnavailableCause.notOverWifi &&
            score.unmeasured.contains(check.kind))
          check.kind,
    ];
    final unmeasured =
        score.unmeasured.where((kind) => !offWifi.contains(kind)).toList();

    return [
      if (score.value == null) AppStrings.dashboardScoreUnavailable,
      if (score.isInconclusive)
        AppStrings.blockedScore(names(score.blockedByNetwork)),
      if (offWifi.isNotEmpty) AppStrings.notOverWifiScore(names(offWifi)),
      // As [SecurityScore.isPartial], minus the kinds named above.
      if (score.value != null && unmeasured.isNotEmpty)
        AppStrings.partialScore(names(unmeasured)),
      if (score.ungraded.isNotEmpty)
        AppStrings.ungradedScore(names(score.ungraded)),
      AppStrings.scoreCoverage(score.measuredWeight, score.totalWeight),
      AppStrings.reportScoreMethod,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final lines = linesFor(result);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines) ...[
          Text(
            line,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
          const SizedBox(height: 4),
        ],
      ],
    );
  }
}

/// The score circle's stand-in when nothing could be measured: a grey track
/// and an em dash, so no verdict is asserted where no evidence exists.
class _UnscoredCircle extends StatelessWidget {
  const _UnscoredCircle({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.containerHighest, width: 10),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppStrings.dashboardScorePlaceholder,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
              Text(
                AppStrings.dashboardScoreOutOf,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rescan control. It dispatches a real scan on the shared bloc — the old
/// `Navigator.pop()` could not work inside the shell, which holds one page —
/// and shows the scan running in place instead of offering a tap that is
/// swallowed.
class _RescanButton extends StatelessWidget {
  const _RescanButton({required this.isScanning});

  final bool isScanning;

  @override
  Widget build(BuildContext context) {
    if (isScanning) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.containerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primaryLight,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              AppStrings.dashboardScanning,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: AppColors.primaryLight,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
            ),
          ],
        ),
      );
    }

    return GradientButton(
      label: AppStrings.reportRunNewScan,
      leadingIcon: const Icon(Icons.refresh_rounded,
          color: AppColors.textOnDark, size: 18),
      onPressed: () =>
          context.read<WifiScanBloc>().add(const WifiScanStarted()),
    );
  }
}

/// A real problem reported above the figures: a failed rescan, a denied
/// permission, or a scan that could not be written to history. The report it
/// sits over is still the last set of real measurements.
class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.riskyAmber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded,
              color: AppColors.riskyAmber, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.riskyAmber,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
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
