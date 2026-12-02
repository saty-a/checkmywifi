import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/common/widgets/gradient_button.dart';
import '../../../../core/common/widgets/score_circle_widget.dart';
import '../../../../core/config/injection_modules/service_locator.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../wifi_scan/domain/entities/scan_permission.dart';
import '../../../wifi_scan/domain/entities/scan_result.dart';
import '../../../wifi_scan/domain/entities/security_check.dart';
import '../../../wifi_scan/domain/entities/wifi_info.dart';
import '../../../wifi_scan/domain/wifi_capability_parser.dart';
import '../../../wifi_scan/presentation/bloc/wifi_scan_bloc.dart';
import '../../../wifi_scan/presentation/widgets/permission_notice.dart';
import '../../domain/check_display_info.dart';
import '../bloc/security_report_bloc.dart';
import '../widgets/check_bento_card.dart';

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
            }
          },
          child: BlocBuilder<WifiScanBloc, WifiScanState>(
            builder: (context, scanState) =>
                BlocBuilder<SecurityReportBloc, SecurityReportState>(
              builder: (context, reportState) => switch (reportState) {
                SecurityReportInitial() => _PlaceholderView(
                    scanState: scanState,
                  ),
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
    final checks = result.checks.map(CheckDisplayInfo.fromCheck).toList();
    final isScanning = scanState is WifiScanInProgress;

    // A problem with the scan that is worth saying out loud without throwing
    // the last real report away: a failed rescan, a denied permission, or a
    // scan that succeeded but could not be written to history.
    final notice = switch (scanState) {
      WifiScanFailure(:final message) => message,
      WifiScanSuccess(:final historyWarning) => historyWarning,
      WifiScanInitial() || WifiScanInProgress() => null,
    };

    // The permission shortfall is its own banner with its own prompt, so the
    // Reports tab can grant what the radio read needs without going Home.
    final permission = switch (scanState) {
      WifiScanSuccess(:final permission) => permission,
      WifiScanFailure(:final permission) => permission,
      WifiScanInitial() || WifiScanInProgress() => null,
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
                  AppStrings.measuredAt(_formatTime(result.timestamp)),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 24),

                // Score summary — the circle is only coloured and numbered
                // when a score exists. Nothing measurable means no number.
                Row(
                  children: [
                    if (result.scoreValue != null)
                      ScoreCircleWidget(
                          score: result.scoreValue!, size: 100, strokeWidth: 10)
                    else
                      const _UnscoredCircle(size: 100),
                    const SizedBox(width: 20),
                    Expanded(child: _NetworkHeader(result: result)),
                  ],
                ),
                const SizedBox(height: 16),

                _ScoreBasis(
                    score: result.score, gradedCount: result.gradedCount),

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
                _NetworkFacts(wifiInfo: result.wifiInfo),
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

  static String _formatTime(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }
}

/// The network the report is about, plus two badges that are both computed
/// from the result: how many checks passed, and the real VPN-tunnel verdict.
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
              // Graded checks only: an informational readout cannot pass, so
              // simply not running a VPN no longer turns this badge red and
              // shrinks the tally.
              label: AppStrings.checksPassed(
                  result.passedCount, result.gradedCount),
              color: result.failedCount > 0
                  ? AppColors.dangerRed
                  : AppColors.safeGreen,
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

/// What the score was computed from: the coverage, the kinds that could not be
/// measured here, and the one-line description of the method.
class _ScoreBasis extends StatelessWidget {
  const _ScoreBasis({required this.score, required this.gradedCount});

  final SecurityScore score;

  /// How many checks are gradeable at all, so "blocked 3 of 6" counts the
  /// same denominator the headline badge does.
  final int gradedCount;

  @override
  Widget build(BuildContext context) {
    final lines = <String>[
      if (score.value == null) AppStrings.dashboardScoreUnavailable,
      if (score.isInconclusive)
        AppStrings.inconclusiveScore(
            score.blockedByNetwork.length, gradedCount),
      if (score.isPartial)
        AppStrings.partialScore(
          score.unmeasured.map(CheckDisplayInfo.nameOf).join(', '),
        ),
      AppStrings.scoreCoverage(score.measuredWeight, score.totalWeight),
      AppStrings.reportScoreMethod,
    ];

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

/// The measured radio and address facts, each rendered only when it was
/// actually read. A field the device could not report is left out instead of
/// being filled with a plausible value.
class _NetworkFacts extends StatelessWidget {
  const _NetworkFacts({required this.wifiInfo});

  final WifiInfo wifiInfo;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      if (wifiInfo.cipher != null)
        (AppStrings.dashboardCipherLabel, wifiInfo.cipher!),
      if (wifiInfo.signalDbm != null)
        (
          AppStrings.dashboardSignalLabel,
          AppStrings.signalWithQuality(wifiInfo.signalDbm!,
              WifiCapabilityParser.signalQualityOf(wifiInfo.signalDbm!)),
        ),
      if (wifiInfo.channel != null && wifiInfo.band != null)
        (
          AppStrings.dashboardChannelLabel,
          AppStrings.channelOnBand(wifiInfo.channel!, wifiInfo.band!)
        )
      else if (wifiInfo.band != null)
        (AppStrings.dashboardBandLabel, wifiInfo.band!),
      if (wifiInfo.standard != null)
        (AppStrings.dashboardStandardLabel, wifiInfo.standard!),
      if (wifiInfo.pmf != PmfState.unknown)
        (AppStrings.dashboardPmfLabel, _pmfLabel(wifiInfo.pmf)),
      if (wifiInfo.ipAddress != null)
        (AppStrings.dashboardIpLabel, wifiInfo.ipAddress!),
      if (wifiInfo.gatewayIp != null)
        (AppStrings.dashboardGatewayLabel, wifiInfo.gatewayIp!),
      if (wifiInfo.subnetMask != null)
        (AppStrings.dashboardSubnetLabel, wifiInfo.subnetMask!),
    ];

    if (rows.isEmpty) {
      return Text(
        wifiInfo.securityUnavailableReason ??
            AppStrings.dashboardNoMeasurements,
        style: Theme.of(context).textTheme.bodySmall,
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.containerBackground,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    value,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _pmfLabel(PmfState pmf) => switch (pmf) {
        PmfState.requiredByAp => AppStrings.pmfRequired,
        PmfState.capable => AppStrings.pmfCapable,
        PmfState.absent => AppStrings.pmfAbsent,
        PmfState.unknown => AppStrings.pmfUnknown,
      };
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
