import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/common/widgets/score_circle_widget.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../../core/platform/system_settings.dart';
import '../../../history/presentation/history_time_format.dart';
import '../../domain/entities/scan_permission.dart';
import '../../domain/entities/scan_result.dart';
import '../../domain/entities/security_check.dart';
import '../bloc/wifi_scan_bloc.dart';
import '../widgets/action_buttons_row.dart';
import '../widgets/network_stats_card.dart';
import '../widgets/permission_notice.dart';
import '../widgets/security_insight_card.dart';
import '../widgets/verdict_card.dart';
import '../verdict_copy.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  /// The most recent result, kept so a rescan can leave it on screen with the
  /// button showing the scan in flight instead of blanking the dashboard.
  ScanResult? _lastResult;

  @override
  void initState() {
    super.initState();
    // WifiScanBloc is a shell-wide singleton that outlives this page, so a
    // scan starts only when nothing has been scanned yet. An unconditional
    // scan here re-ran on every return to the Home tab and wrote a history
    // entry for navigation rather than for a measurement.
    //
    // The first scan only reads the permission state; it never prompts.
    // Onboarding has already asked, and asking again on every cold start
    // re-prompted users who had just refused or chosen to continue without
    // it — and on Android 11+ a second refusal is permanent, leaving only
    // the system settings. A refusal narrows the scan instead of cancelling
    // it, and the PermissionNotice button is where the prompt lives.
    if (context.read<WifiScanBloc>().state is WifiScanInitial) {
      context.read<WifiScanBloc>().add(const WifiScanStarted());
    }
  }

  /// Dispatches a real rescan and resolves when it has finished, so the
  /// pull-to-refresh spinner tracks the measurement rather than a timer.
  Future<void> _rescan() async {
    final bloc = context.read<WifiScanBloc>();
    bloc.add(const WifiScanStarted());
    await bloc.stream.firstWhere((s) => s is! WifiScanInProgress);
  }

  void _requestPermission() =>
      context.read<WifiScanBloc>().add(const WifiScanPermissionRequested());

  /// Shows what the VPN check actually found, then opens the real VPN screen.
  ///
  /// On Android that is `Settings.ACTION_VPN_SETTINGS`, through the
  /// MethodChannel in MainActivity — no package in pubspec.yaml can reach it.
  /// On iOS Apple permits only this app's own settings page, so the button
  /// says "Open Settings" rather than implying a VPN screen it cannot reach.
  Future<void> _showVpnSettings(SecurityCheck? vpnCheck) async {
    final isAndroid = Platform.isAndroid;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.containerBackground,
        title: const Text(AppStrings.vpnSectionTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _vpnStateLabel(vpnCheck),
              style: Theme.of(dialogContext).textTheme.titleSmall?.copyWith(
                    color: vpnCheck?.present ?? false
                        ? AppColors.safeGreen
                        : AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            if (vpnCheck != null) ...[
              const SizedBox(height: 6),
              Text(
                vpnCheck.detail,
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            Text(
              isAndroid
                  ? AppStrings.vpnSettingsHintAndroid
                  : AppStrings.vpnSettingsHintIos,
              style: Theme.of(dialogContext)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(AppStrings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAndroid
                ? AppStrings.vpnOpenVpnSettings
                : AppStrings.vpnOpenAppSettings),
          ),
        ],
      ),
    );

    if (!(confirmed ?? false)) return;

    final outcome = await SystemSettings.openVpnSettings();
    if (!mounted || outcome != VpnSettingsOutcome.failed) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(AppStrings.vpnSettingsUnavailable)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: BlocConsumer<WifiScanBloc, WifiScanState>(
          listener: (context, state) {
            // A failed scan also drops the old result, so that a retry does
            // not bring back a verdict about a network the phone may have
            // left.
            if (state is WifiScanSuccess) {
              setState(() => _lastResult = state.result);
            } else if (state is WifiScanFailure) {
              setState(() => _lastResult = null);
            }
          },
          builder: (context, state) => switch (state) {
            WifiScanInitial() => const _ScanningView(),
            WifiScanInProgress() => _lastResult == null
                ? const _ScanningView()
                : _buildSuccess(_lastResult!, isScanning: true),
            WifiScanSuccess(
              :final result,
              :final permission,
              :final historyWarning
            ) =>
              _buildSuccess(
                result,
                permission: permission,
                historyWarning: historyWarning,
              ),
            WifiScanFailure(:final message, :final permission) => _FailureView(
                message: message,
                permission: permission,
                onRetry: () =>
                    context.read<WifiScanBloc>().add(const WifiScanStarted()),
                onGrantPermission: _requestPermission,
              ),
          },
        ),
      ),
    );
  }

  Widget _buildSuccess(
    ScanResult result, {
    bool isScanning = false,
    ScanPermission permission = const ScanPermission.granted(),
    String? historyWarning,
  }) {
    return _SuccessView(
      result: result,
      isScanning: isScanning,
      permission: permission,
      historyWarning: historyWarning,
      onScanAgain: () =>
          context.read<WifiScanBloc>().add(const WifiScanStarted()),
      onRefresh: _rescan,
      onGrantPermission: _requestPermission,
      // No route `extra`: the Reports tab reads the same shell-wide
      // WifiScanBloc, so the report is there however it is reached.
      onViewReport: () => context.go('/reports'),
      onViewNearby: () => context.push('/nearby'),
      onVpnSettings: () =>
          _showVpnSettings(result.checkOf(SecurityCheckKind.vpn)),
    );
  }
}

String _vpnStateLabel(SecurityCheck? check) => switch (check?.present) {
      true => AppStrings.vpnActive,
      false => AppStrings.vpnInactive,
      null => AppStrings.vpnUnknown,
    };

String _kindLabel(SecurityCheckKind kind) => switch (kind) {
      SecurityCheckKind.encryption => AppStrings.reportCheckEncryption,
      SecurityCheckKind.evilTwin => AppStrings.reportCheckEvilTwin,
      SecurityCheckKind.captivePortal => AppStrings.reportCheckCaptivePortal,
      SecurityCheckKind.dns => AppStrings.reportCheckDns,
      SecurityCheckKind.tls => AppStrings.reportCheckTls,
      SecurityCheckKind.latency => AppStrings.reportCheckLatency,
      SecurityCheckKind.vpn => AppStrings.reportCheckVpn,
      SecurityCheckKind.proxy => AppStrings.reportCheckProxy,
      SecurityCheckKind.httpsDowngrade => AppStrings.reportCheckHttpsDowngrade,
    };

/// Shown before any measurement exists. No score is asserted while the scan is
/// still running — a scored circle here painted a red 0/100 over a network
/// nothing had evaluated yet.
class _ScanningView extends StatelessWidget {
  const _ScanningView();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _IndeterminateScoreCircle(size: 160, spinning: true),
          const SizedBox(height: 24),
          Text(
            AppStrings.dashboardScanning,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// A grey track with an em dash where the number goes: used while scanning and
/// when nothing on this device could be measured at all.
class _IndeterminateScoreCircle extends StatelessWidget {
  const _IndeterminateScoreCircle({
    required this.size,
    required this.spinning,
  });

  final double size;
  final bool spinning;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              strokeWidth: 12,
              value: spinning ? null : 1,
              color: spinning
                  ? AppColors.textSecondary
                  : AppColors.dividerSubtle,
              backgroundColor: AppColors.dividerSubtle,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppStrings.dashboardScorePlaceholder,
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              Text(
                AppStrings.dashboardScoreOutOf,
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SuccessView extends StatelessWidget {
  const _SuccessView({
    required this.result,
    required this.isScanning,
    required this.permission,
    required this.historyWarning,
    required this.onScanAgain,
    required this.onRefresh,
    required this.onGrantPermission,
    required this.onViewReport,
    required this.onViewNearby,
    required this.onVpnSettings,
  });

  final ScanResult result;
  final bool isScanning;
  final ScanPermission permission;
  final String? historyWarning;
  final VoidCallback onScanAgain;
  final Future<void> Function() onRefresh;
  final VoidCallback onGrantPermission;
  final VoidCallback onViewReport;
  final VoidCallback onViewNearby;
  final VoidCallback onVpnSettings;

  @override
  Widget build(BuildContext context) {
    final score = result.scoreValue;
    final verdict = result.verdict;

    // The ring takes the verdict's colour, not the score band's: an average
    // of 85 over a rejected certificate is drawn red, because the headline
    // answer is "not secure" and the two must not disagree.
    final verdictColor = VerdictCopy.color(verdict.level);

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.safeGreen,
      backgroundColor: AppColors.containerBackground,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              child: Column(
                children: [
                  // Top bar
                  Row(
                    children: [
                      Text(
                        AppStrings.appName,
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const Spacer(),
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: AppColors.containerHighest,
                        child: const Icon(Icons.person_rounded,
                            color: AppColors.textSecondary, size: 20),
                      ),
                    ],
                  ),

                  // A refused permission no longer replaces the whole screen:
                  // the scan ran, these numbers are real, and this says what
                  // is missing and offers the prompt that can fix it.
                  if (!permission.granted) ...[
                    const SizedBox(height: 16),
                    PermissionNotice(
                      permission: permission,
                      onGrantPermission: onGrantPermission,
                    ),
                  ],
                  const SizedBox(height: 28),

                  // The verdict leads: the network it is about, when it was
                  // measured, then the answer and its reasons.
                  Text(
                    // The data layer leaves the SSID null when the OS will not
                    // disclose it, so the fallback copy is decided here.
                    result.wifiInfo.ssid ?? AppStrings.dashboardUnknownNetwork,
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 4),
                  // A date and time rather than "5m ago", which would go
                  // wrong while the page stays open.
                  Text(
                    AppStrings.measuredAt(HistoryTimeFormat.full(
                      result.timestamp,
                      MaterialLocalizations.of(context),
                      alwaysUse24HourFormat:
                          MediaQuery.alwaysUse24HourFormatOf(context),
                    )),
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  VerdictChip(level: verdict.level),
                  const SizedBox(height: 16),

                  // The answer to the question the user opened the app with.
                  // When the network blocked a check the verdict depends on,
                  // it says so itself; a second, amber "Inconclusive" line
                  // here only repeated it — or, for a blocked latency probe
                  // the verdict ignores, contradicted a "Secure" headline.
                  // The blocked count is in the card below.
                  VerdictCard(verdict: verdict, onTap: onViewReport),
                  const SizedBox(height: 20),

                  // The score comes after the verdict and is drawn smaller: it is
                  // a summary of the checks, and a large number above the words
                  // "Not secure" read as the answer (issue #20).
                  if (score == null)
                    const _IndeterminateScoreCircle(
                        size: 120, spinning: false)
                  else
                    ScoreCircleWidget(
                        score: score,
                        size: 120,
                        strokeWidth: 10,
                        color: verdictColor),
                  const SizedBox(height: 4),
                  Text(
                    score == null
                        ? AppStrings.dashboardScoreUnavailable
                        : AppStrings.scoreSecondaryLabel,
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),

                  // Names a verdict that was measured but could not be graded.
                  if (result.score.ungraded.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      AppStrings.ungradedScore(
                        result.score.ungraded.map(_kindLabel).join(', '),
                      ),
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: AppColors.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                  ],

                  // Names the checks that could not run here at all.
                  if (result.score.isPartial) ...[
                    const SizedBox(height: 8),
                    Text(
                      AppStrings.partialScore(
                        result.score.unmeasured.map(_kindLabel).join(', '),
                      ),
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: AppColors.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                  ],

                  if (historyWarning != null) ...[
                    const SizedBox(height: 12),
                    _HistoryWarning(reason: historyWarning!),
                  ],
                  const SizedBox(height: 28),

                  ActionButtonsRow(
                    onScanAgain: onScanAgain,
                    onVpnSettings: onVpnSettings,
                    onViewNearby: onViewNearby,
                    isScanning: isScanning,
                    vpnCheck: result.checkOf(SecurityCheckKind.vpn),
                  ),
                  const SizedBox(height: 24),

                  NetworkStatsCard(wifiInfo: result.wifiInfo),
                  const SizedBox(height: 16),

                  SecurityInsightCard(
                    scanResult: result,
                    onViewReport: onViewReport,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The scan itself succeeded; only the history write failed. Said plainly,
/// because the numbers on screen are still real.
class _HistoryWarning extends StatelessWidget {
  const _HistoryWarning({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.warning_amber_rounded,
            color: AppColors.riskyAmber, size: 16),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            AppStrings.historySaveFailed(reason),
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: AppColors.riskyAmber),
          ),
        ),
      ],
    );
  }
}

class _FailureView extends StatelessWidget {
  const _FailureView({
    required this.message,
    required this.permission,
    required this.onRetry,
    required this.onGrantPermission,
  });

  final String message;
  final ScanPermission permission;
  final VoidCallback onRetry;
  final VoidCallback onGrantPermission;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded,
                color: AppColors.dangerRed, size: 56),
            const SizedBox(height: 16),
            Text(
              AppStrings.dashboardScanFailedTitle,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text(AppStrings.retry),
            ),
            // A failed scan on a device that also refused the permission still
            // gets the prompt, rather than only a retry that hits the same
            // shortfall again.
            if (!permission.granted) ...[
              const SizedBox(height: 20),
              PermissionNotice(
                permission: permission,
                onGrantPermission: onGrantPermission,
                scanRan: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
