import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_scan/wifi_scan.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../domain/entities/wifi_info.dart';
import '../../domain/wifi_capability_parser.dart';
import '../security_tier_palette.dart';

class NearbyPage extends StatefulWidget {
  const NearbyPage({super.key});

  @override
  State<NearbyPage> createState() => _NearbyPageState();
}

class _NearbyPageState extends State<NearbyPage> {
  _ViewState _state = const _Loading();
  StreamSubscription<List<WiFiAccessPoint>>? _sub;
  DateTime? _lastUpdated;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _startRealtime();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<bool> _requestPermissions() async {
    final permissions = <Permission>[Permission.locationWhenInUse];
    if (Platform.isAndroid) permissions.add(Permission.nearbyWifiDevices);

    for (final p in permissions) {
      if (await p.isPermanentlyDenied) {
        if (mounted) setState(() => _state = const _PermissionDenied());
        return false;
      }
    }

    final statuses = await permissions.request();
    if (!mounted) return false;

    final allGranted =
        statuses.values.every((s) => s.isGranted || s.isLimited);
    if (!allGranted) {
      setState(() => _state = const _PermissionDenied());
      return false;
    }
    return true;
  }

  Future<void> _startRealtime() async {
    final hasPermission = await _requestPermissions();
    if (!hasPermission || !mounted) return;

    // Verify we can get scanned results before subscribing to the stream
    final canGet = await WiFiScan.instance.canGetScannedResults();
    if (!mounted) return;
    if (canGet != CanGetScannedResults.yes) {
      setState(() => _state = const _ScanUnsupported());
      return;
    }

    // Subscribe to the live stream — fires whenever Android has new scan results
    _sub = WiFiScan.instance.onScannedResultsAvailable.listen(
      (aps) {
        if (!mounted) return;
        aps.sort((a, b) => b.level.compareTo(a.level));
        setState(() {
          _state = _Loaded(networks: aps);
          _lastUpdated = DateTime.now();
          _isRefreshing = false;
        });
      },
      onError: (_) {
        if (mounted) setState(() => _isRefreshing = false);
      },
    );

    // Trigger the first scan immediately
    await _triggerScan();
  }

  Future<void> _triggerScan() async {
    if (!mounted) return;
    final canScan = await WiFiScan.instance.canStartScan();
    if (!mounted) return;

    if (canScan == CanStartScan.yes) {
      if (_state is _Loaded) {
        setState(() => _isRefreshing = true);
      }
      await WiFiScan.instance.startScan();
    } else {
      // Throttled — fetch cached results directly
      final canGet = await WiFiScan.instance.canGetScannedResults();
      if (canGet == CanGetScannedResults.yes) {
        final results = await WiFiScan.instance.getScannedResults();
        if (!mounted) return;
        results.sort((a, b) => b.level.compareTo(a.level));
        setState(() {
          _state = _Loaded(networks: results);
          _lastUpdated = DateTime.now();
          _isRefreshing = false;
        });
      }
    }
  }

  Future<void> _manualRescan() => _triggerScan();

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
                _PermissionDenied() =>
                  _PermissionDeniedView(onOpenSettings: openAppSettings),
                _ScanUnsupported() => _UnsupportedView(onRetry: _startRealtime),
                _Loaded(:final networks) when networks.isEmpty =>
                  _EmptyView(onRescan: _manualRescan),
                _Loaded(:final networks) => _NetworkListView(
                    networks: networks,
                    updatedAt: _updatedLabel,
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

final class _PermissionDenied extends _ViewState {
  const _PermissionDenied();
}

final class _ScanUnsupported extends _ViewState {
  const _ScanUnsupported();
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
    required this.onRescan,
  });

  final List<WiFiAccessPoint> networks;
  final String updatedAt;
  final VoidCallback onRescan;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: networks.length + 1, // +1 for header
      separatorBuilder: (_, i) => i == 0 ? const SizedBox(height: 12) : const SizedBox(height: 8),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Row(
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
        }
        return _NetworkTile(ap: networks[i - 1]);
      },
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

class _PermissionDeniedView extends StatelessWidget {
  const _PermissionDeniedView({required this.onOpenSettings});

  final Future<bool> Function() onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.location_off_rounded,
                color: AppColors.dangerRed, size: 56),
            const SizedBox(height: 16),
            Text(
              AppStrings.nearbyPermissionDenied,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: () => onOpenSettings(),
              icon: const Icon(Icons.settings_rounded),
              label: const Text(AppStrings.permissionOpenSettings),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnsupportedView extends StatelessWidget {
  const _UnsupportedView({required this.onRetry});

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
              AppStrings.nearbyUnsupported,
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
  const _EmptyView({required this.onRescan});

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
              AppStrings.nearbyEmpty,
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
