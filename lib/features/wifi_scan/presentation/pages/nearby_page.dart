import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_scan/wifi_scan.dart';

import '../../../../core/config/injection_modules/service_locator.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../domain/entities/scan_permission.dart';
import '../../domain/entities/wifi_info.dart';
import '../../domain/repositories/scan_permission_gate.dart';
import '../../domain/wifi_capability_parser.dart';
import '../security_tier_palette.dart';

/// How long a scan Android accepted may stay silent before the spinner is
/// released. Results normally arrive within a few seconds; a scan that was
/// accepted but never reported back used to keep the Rescan button disabled
/// until the page was closed.
const _kScanReportTimeout = Duration(seconds: 10);

/// Why the nearby list cannot be shown.
///
/// One value per distinct fix, so the page can say what is actually wrong. A
/// single "needs location services" message used to cover an iPhone, a
/// refused permission and a failed scan alike, and blamed the location switch
/// for all three.
enum NearbyBlocker {
  /// Apple gives no app a list of nearby access points.
  notOnIphone,

  /// The plugin reports that this device cannot scan at all.
  notSupported,

  /// The location service, a device-wide switch, is off.
  serviceOff,

  /// Location is not granted yet, and the system prompt can still be shown.
  permissionRequired,

  /// Location was refused for good; only the system settings can undo it.
  permissionBlocked,

  /// Only approximate location is granted, and Android scans need precise.
  preciseRequired,

  /// Android refused to start a scan without saying why.
  scanFailed;

  /// The blocker behind a permission answer, or null when it was granted.
  static NearbyBlocker? fromPermission(ScanPermission permission) {
    if (permission.granted) return null;
    return switch (permission.problem) {
      ScanPermissionProblem.serviceOff => serviceOff,
      ScanPermissionProblem.permanentlyDenied => permissionBlocked,
      ScanPermissionProblem.approximate => preciseRequired,
      ScanPermissionProblem.denied || null => permissionRequired,
    };
  }

  /// The blocker behind `canStartScan`, or null when a scan may start.
  static NearbyBlocker? fromCanStartScan(CanStartScan can) => switch (can) {
        CanStartScan.yes => null,
        CanStartScan.notSupported => notSupported,
        CanStartScan.noLocationPermissionRequired => permissionRequired,
        CanStartScan.noLocationPermissionDenied => permissionBlocked,
        CanStartScan.noLocationPermissionUpgradeAccuracy => preciseRequired,
        CanStartScan.noLocationServiceDisabled => serviceOff,
        CanStartScan.failed => scanFailed,
      };

  /// The blocker behind `canGetScannedResults`, or null when the results may
  /// be read.
  static NearbyBlocker? fromCanGetScannedResults(CanGetScannedResults can) =>
      switch (can) {
        CanGetScannedResults.yes => null,
        CanGetScannedResults.notSupported => notSupported,
        CanGetScannedResults.noLocationPermissionRequired =>
          permissionRequired,
        CanGetScannedResults.noLocationPermissionDenied => permissionBlocked,
        CanGetScannedResults.noLocationPermissionUpgradeAccuracy =>
          preciseRequired,
        CanGetScannedResults.noLocationServiceDisabled => serviceOff,
      };

  /// What the page tells the user for this blocker.
  String get message => switch (this) {
        notOnIphone => AppStrings.nearbyNotOnIphone,
        notSupported => AppStrings.nearbyNotSupported,
        serviceOff => AppStrings.nearbyServiceOff,
        permissionRequired => AppStrings.nearbyPermissionDenied,
        permissionBlocked => AppStrings.nearbyPermissionBlocked,
        preciseRequired => AppStrings.nearbyPreciseRequired,
        scanFailed => AppStrings.nearbyScanFailed,
      };
}

class NearbyPage extends StatefulWidget {
  const NearbyPage({super.key});

  @override
  State<NearbyPage> createState() => _NearbyPageState();
}

class _NearbyPageState extends State<NearbyPage> with WidgetsBindingObserver {
  /// The same gate the scan uses, so this page and the dashboard cannot
  /// disagree about whether access was granted.
  final ScanPermissionGate _permissions = sl<ScanPermissionGate>();

  _ViewState _state = const _Loading();
  StreamSubscription<List<WiFiAccessPoint>>? _sub;

  /// When the results stream last delivered while this page listened. The
  /// system's cache holds that same delivery, so it stays true for cached
  /// results; it is null until a delivery has actually arrived.
  DateTime? _lastUpdated;
  bool _isRefreshing = false;

  /// Why the list on screen is not the result of the scan just asked for.
  String? _notice;

  Timer? _scanTimeout;

  /// True while an access check or the permission prompt is in flight. The
  /// prompt pauses and resumes the app, and the resume must not start a
  /// second check on top of the first.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scanTimeout?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the system settings, the user may have granted access
    // or switched location on. Re-check rather than keep the old message up.
    if (state == AppLifecycleState.resumed && _state is _Blocked) _start();
  }

  /// Checks access and, when nothing blocks the radio, starts listening.
  ///
  /// [prompt] is true only for the "Grant Permission" button. Mounting and
  /// resuming read the permission without asking, so opening this page never
  /// throws a dialog at the user, and a refusal is not asked again until they
  /// choose to.
  Future<void> _start({bool prompt = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      final blocker = await _accessBlocker(prompt: prompt);
      if (!mounted) return;
      if (blocker != null) {
        setState(() => _state = _Blocked(blocker));
        return;
      }
      setState(() => _state = const _Loading());
      await _startRealtime();
    } catch (_) {
      // A platform error (no activity, plugin missing) is not a refusal and
      // not an empty sky: say scanning could not start, and offer Retry.
      if (mounted) setState(() => _state = const _Failed());
    } finally {
      _busy = false;
    }
  }

  /// What stands between this page and the radio, or null when nothing does.
  Future<NearbyBlocker?> _accessBlocker({required bool prompt}) async {
    // Answered before the permission system is touched: Apple lets no app
    // list nearby access points, so a location prompt could never lead to one.
    if (Platform.isIOS) return NearbyBlocker.notOnIphone;
    if (!Platform.isAndroid) return NearbyBlocker.notSupported;

    final permission =
        prompt ? await _permissions.request() : await _permissions.read();
    final refused = NearbyBlocker.fromPermission(permission);
    if (refused != null) return refused;

    // askPermissions is off everywhere: the gate owns the prompt, and letting
    // the plugin ask as well would put a second dialog in front of the user.
    return NearbyBlocker.fromCanGetScannedResults(
      await WiFiScan.instance.canGetScannedResults(askPermissions: false),
    );
  }

  Future<void> _startRealtime() async {
    await _sub?.cancel();
    if (!mounted) return;
    // The stream fires whenever Android has new scan results, including scans
    // the system or another app asked for.
    _sub = WiFiScan.instance.onScannedResultsAvailable.listen(
      _onResults,
      onError: (Object _) => _onScanFailed(),
    );
    await _triggerScan();
  }

  void _onResults(List<WiFiAccessPoint> aps) {
    _scanTimeout?.cancel();
    if (!mounted) return;
    setState(() {
      _state = _Loaded(networks: _sortedByLevel(aps));
      _lastUpdated = DateTime.now();
      _isRefreshing = false;
      _notice = null;
    });
  }

  Future<void> _triggerScan() async {
    if (!mounted || _isRefreshing) return;
    try {
      final blocker = NearbyBlocker.fromCanStartScan(
        await WiFiScan.instance.canStartScan(askPermissions: false),
      );
      if (!mounted) return;
      if (blocker != null) {
        // Access changed since the list loaded, e.g. location was switched
        // off. Saying so beats a refresh that can never finish.
        setState(() => _state = _Blocked(blocker));
        return;
      }

      setState(() => _isRefreshing = true);
      final started = await WiFiScan.instance.startScan();
      if (!mounted) return;
      if (!started) {
        // A refused scan sends nothing on the stream, so waiting for one
        // would spin forever. Show what the system last saw, and say why.
        await _showCachedResults(AppStrings.nearbyScanThrottled);
        return;
      }
      _scanTimeout?.cancel();
      _scanTimeout = Timer(_kScanReportTimeout, _onScanTimeout);
    } catch (_) {
      _onScanFailed();
    }
  }

  void _onScanTimeout() {
    if (!mounted || !_isRefreshing) return;
    unawaited(_showCachedResults(
      AppStrings.nearbyScanTimedOut(_kScanReportTimeout.inSeconds),
    ));
  }

  /// Replaces the list with the system's cached results when no fresh scan
  /// is coming, and keeps [notice] up to say so. [_lastUpdated] is left alone:
  /// the cache holds the last delivery this page already stamped, and before
  /// any delivery its age is unknown, so no time is invented for it.
  Future<void> _showCachedResults(String notice) async {
    _scanTimeout?.cancel();
    try {
      final blocker = NearbyBlocker.fromCanGetScannedResults(
        await WiFiScan.instance.canGetScannedResults(askPermissions: false),
      );
      if (!mounted) return;
      if (blocker != null) {
        setState(() {
          _isRefreshing = false;
          _state = _Blocked(blocker);
        });
        return;
      }
      final cached = _sortedByLevel(await WiFiScan.instance.getScannedResults());
      if (!mounted) return;
      setState(() {
        _isRefreshing = false;
        _state = _Loaded(networks: cached);
        _notice = notice;
      });
    } catch (_) {
      _onScanFailed();
    }
  }

  /// A scan that could not start or failed on the stream. With a list on
  /// screen the list stays and a notice says the refresh failed; with nothing
  /// to show yet the page says scanning could not start.
  void _onScanFailed() {
    _scanTimeout?.cancel();
    if (!mounted) return;
    setState(() {
      _isRefreshing = false;
      if (_state is _Loaded) {
        _notice = AppStrings.nearbyScanFailed;
      } else {
        _state = const _Failed();
      }
    });
  }

  void _retry() {
    if (_busy) return;
    setState(() {
      _state = const _Loading();
      _notice = null;
    });
    _start();
  }

  Future<void> _manualRescan() => _triggerScan();

  static List<WiFiAccessPoint> _sortedByLevel(List<WiFiAccessPoint> aps) =>
      [...aps]..sort((a, b) => b.level.compareTo(a.level));

  String get _updatedLabel {
    if (_lastUpdated == null) return '';
    final t = _lastUpdated!;
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    final s = t.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isLoaded = _state is _Loaded;

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppStrings.nearbyTitle),
        backgroundColor: AppColors.containerBackground,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (isLoaded) ...[
            IconButton(
              icon: _isRefreshing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.safeGreen,
                      ),
                    )
                  : const Icon(Icons.refresh_rounded),
              onPressed: _isRefreshing ? null : _manualRescan,
              tooltip: AppStrings.nearbyRefresh,
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Thin refresh bar shown during background re-scan
            if (isLoaded && _isRefreshing)
              LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: AppColors.containerBackground,
                color: AppColors.safeGreen.withValues(alpha: 0.6),
              ),
            Expanded(
              child: switch (_state) {
                _Loading() => const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: AppColors.safeGreen),
                        SizedBox(height: 16),
                        Text(AppStrings.nearbyScanning),
                      ],
                    ),
                  ),
                _Blocked(:final blocker) => _BlockedView(
                    blocker: blocker,
                    onGrant: () => _start(prompt: true),
                    onRetry: _retry,
                  ),
                _Failed() => _FailedView(onRetry: _retry),
                // An empty list after a refused or silent scan is the
                // system's cache, not a measured empty sky, so the notice is
                // shown instead of "No access points found in range".
                _Loaded(:final networks) when networks.isEmpty => _EmptyView(
                    message: _notice ?? AppStrings.nearbyEmpty,
                    onRescan: _manualRescan,
                  ),
                _Loaded(:final networks) => _NetworkListView(
                    networks: networks,
                    updatedAt: _updatedLabel,
                    notice: _notice,
                    onRescan: _manualRescan,
                  ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ── State types ───────────────────────────────────────────────────────────────

sealed class _ViewState {
  const _ViewState();
}

final class _Loading extends _ViewState {
  const _Loading();
}

final class _Blocked extends _ViewState {
  const _Blocked(this.blocker);
  final NearbyBlocker blocker;
}

/// Scanning could not start because of a platform error, not a refusal.
final class _Failed extends _ViewState {
  const _Failed();
}

final class _Loaded extends _ViewState {
  const _Loaded({required this.networks});
  final List<WiFiAccessPoint> networks;
}

// ── Network list ──────────────────────────────────────────────────────────────

class _NetworkListView extends StatelessWidget {
  const _NetworkListView({
    required this.networks,
    required this.updatedAt,
    required this.notice,
    required this.onRescan,
  });

  final List<WiFiAccessPoint> networks;
  final String updatedAt;
  final String? notice;
  final VoidCallback onRescan;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: networks.length + 1, // +1 for header
      separatorBuilder: (_, i) => i == 0 ? const SizedBox(height: 12) : const SizedBox(height: 8),
      itemBuilder: (context, i) {
        if (i == 0) {
          final header = Row(
            children: [
              Text(
                AppStrings.nearbyFoundCount(networks.length),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
              const Spacer(),
              if (updatedAt.isNotEmpty)
                Text(
                  AppStrings.nearbyUpdatedAt(updatedAt),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary.withValues(alpha: 0.6),
                      ),
                ),
            ],
          );
          final text = notice;
          if (text == null) return header;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              const SizedBox(height: 8),
              _NoticeLine(text: text),
            ],
          );
        }
        return _NetworkTile(ap: networks[i - 1]);
      },
    );
  }
}

/// Says why the list on screen is not from the scan just asked for. It is
/// about the scan itself, never about any network's security.
class _NoticeLine extends StatelessWidget {
  const _NoticeLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline_rounded,
            color: AppColors.riskyAmber, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.riskyAmber,
                ),
          ),
        ),
      ],
    );
  }
}

class _NetworkTile extends StatelessWidget {
  const _NetworkTile({required this.ap});

  final WiFiAccessPoint ap;

  // Convert dBm to 0-4 bar level
  int get _bars {
    if (ap.level >= -50) return 4;
    if (ap.level >= -60) return 3;
    if (ap.level >= -70) return 2;
    return 1;
  }

  Color get _signalColor {
    if (ap.level >= -60) return AppColors.safeGreen;
    if (ap.level >= -70) return const Color(0xFFF5A623);
    return AppColors.dangerRed;
  }

  /// The same parser the connected-network read uses, over the access point's
  /// own advertised capabilities.
  ///
  /// The old substring chain tested for the literal 'WPA3'/'WPA2'/'WPA', which
  /// a modern capability string does not contain: a WPA3 access point
  /// advertises `[RSN-SAE-CCMP][ESS][MFPR]` and current WPA2 firmware
  /// advertises `[RSN-PSK-CCMP][ESS]`. Both fell through to 'Open' and were
  /// painted red — the app asserting "Open" where it had measured WPA3-SAE.
  CapabilityParse get _parse => WifiCapabilityParser.parse(ap.capabilities);

  String get _displaySsid {
    final s = ap.ssid.replaceAll('"', '');
    return s.isEmpty ? AppStrings.nearbyHiddenNetwork : s;
  }

  @override
  Widget build(BuildContext context) {
    final bars = _bars;
    final signalColor = _signalColor;
    final parse = _parse;
    // An unparseable capability string is grey "Unknown", never green and
    // never "Open": not knowing is not a measurement.
    final securityColor = securityTierColor(parse.tier);
    final securityLabel = parse.tier == WifiSecurityTier.unknown
        ? AppStrings.nearbySecurityUnknown
        : parse.label;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.containerBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppColors.textSecondary.withValues(alpha: 0.12),
        ),
      ),
      child: Row(
        children: [
          // Signal icon
          _SignalIcon(bars: bars, color: signalColor),
          const SizedBox(width: 14),
          // SSID + security
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _displaySsid,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  ap.bssid,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // Security badge + dBm
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: securityColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  securityLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: securityColor,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              const SizedBox(height: 2),
              // The cipher token the access point actually advertised, not a
              // name for one it was assumed to use.
              if (parse.tier != WifiSecurityTier.unknown)
                Text(
                  parse.cipher,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
              const SizedBox(height: 4),
              Text(
                // Android's own documented RSSI bands, from the one helper
                // the dashboard and the history rows also use.
                AppStrings.signalWithQuality(ap.level,
                    WifiCapabilityParser.signalQualityOf(ap.level)),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: signalColor,
                    ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SignalIcon extends StatelessWidget {
  const _SignalIcon({required this.bars, required this.color});

  final int bars;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 24,
      child: CustomPaint(painter: _BarsPainter(bars: bars, color: color)),
    );
  }
}

class _BarsPainter extends CustomPainter {
  const _BarsPainter({required this.bars, required this.color});

  final int bars;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const total = 4;
    final barWidth = size.width / total - 2;
    for (var i = 0; i < total; i++) {
      final active = i < bars;
      final paint = Paint()
        ..color = active ? color : color.withValues(alpha: 0.2)
        ..style = PaintingStyle.fill;
      final barH = size.height * (0.3 + 0.18 * i);
      final x = i * (barWidth + 2);
      final y = size.height - barH;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, barWidth, barH),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.bars != bars || old.color != color;
}


// ── Edge case views ───────────────────────────────────────────────────────────

/// One message per [NearbyBlocker], with the one action that can clear it,
/// and none where nothing in the app can.
class _BlockedView extends StatelessWidget {
  const _BlockedView({
    required this.blocker,
    required this.onGrant,
    required this.onRetry,
  });

  final NearbyBlocker blocker;
  final VoidCallback onGrant;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (blocker) {
      NearbyBlocker.notOnIphone ||
      NearbyBlocker.notSupported =>
        (Icons.wifi_off_rounded, AppColors.textSecondary),
      NearbyBlocker.serviceOff => (
          Icons.location_disabled_rounded,
          AppColors.riskyAmber,
        ),
      NearbyBlocker.permissionRequired ||
      NearbyBlocker.preciseRequired =>
        (Icons.location_off_rounded, AppColors.riskyAmber),
      NearbyBlocker.permissionBlocked => (
          Icons.location_off_rounded,
          AppColors.dangerRed,
        ),
      NearbyBlocker.scanFailed => (Icons.wifi_off_rounded, AppColors.dangerRed),
    };

    final action = switch (blocker) {
      NearbyBlocker.notOnIphone || NearbyBlocker.notSupported => null,
      NearbyBlocker.permissionRequired => ElevatedButton.icon(
          onPressed: onGrant,
          icon: const Icon(Icons.lock_open_rounded),
          label: const Text(AppStrings.permissionGrant),
        ),
      // Only the system settings page can reverse a permanent refusal or
      // turn approximate location into precise.
      NearbyBlocker.permissionBlocked ||
      NearbyBlocker.preciseRequired =>
        ElevatedButton.icon(
          onPressed: openAppSettings,
          icon: const Icon(Icons.settings_rounded),
          label: const Text(AppStrings.permissionOpenSettings),
        ),
      NearbyBlocker.serviceOff || NearbyBlocker.scanFailed => ElevatedButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text(AppStrings.retry),
        ),
    };

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 56),
            const SizedBox(height: 16),
            Text(
              blocker.message,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[
              const SizedBox(height: 24),
              action,
            ],
          ],
        ),
      ),
    );
  }
}

class _FailedView extends StatelessWidget {
  const _FailedView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded,
                color: AppColors.dangerRed, size: 56),
            const SizedBox(height: 16),
            Text(
              AppStrings.nearbyStartFailed,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text(AppStrings.retry),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView({required this.message, required this.onRescan});

  final String message;
  final VoidCallback onRescan;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_find_rounded,
                color: AppColors.textSecondary, size: 56),
            const SizedBox(height: 16),
            Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: onRescan,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text(AppStrings.dashboardScanAgain),
            ),
          ],
        ),
      ),
    );
  }
}
