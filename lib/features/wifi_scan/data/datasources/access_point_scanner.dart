import 'dart:io';

import 'package:wifi_scan/wifi_scan.dart';

/// Android reports this literal BSSID when location permission or the location
/// service is missing. It is never a real radio address.
const _kRedactedBssid = '02:00:00:00:00:00';

/// Why a scan could not produce access points.
enum ApScanStatus {
  /// Access points were read (the list may still be empty if nothing is in range).
  ok,

  /// The platform forbids access-point scanning. iOS, always.
  unsupportedPlatform,

  /// Location permission is missing or too coarse.
  permissionDenied,

  /// Location services are switched off device-wide.
  locationServiceDisabled,

  /// The platform channel failed.
  unavailable,
}

/// Immutable snapshot of one scanned access point.
///
/// `WiFiAccessPoint` has no public constructor (only `WiFiAccessPoint._fromMap`)
/// so it cannot be built in a unit test. Everything above this boundary sees
/// [ApSnapshot] instead, which can.
class ApSnapshot {
  const ApSnapshot({
    required this.ssid,
    required this.bssid,
    required this.capabilities,
    required this.level,
    required this.frequency,
    this.channelWidthMhz,
    this.standard,
  });

  /// Unquoted SSID, as the scan result carries it. Empty for a hidden network.
  final String ssid;

  /// Radio address, lower-cased.
  final String bssid;

  /// Raw wpa_supplicant flag string, e.g. `[WPA2-PSK-CCMP][ESS]`.
  final String capabilities;

  /// RSSI in dBm (negative).
  final int level;

  /// Primary 20 MHz centre frequency in MHz.
  final int frequency;

  /// Channel bandwidth in MHz, null below API 23 or when unknown.
  final int? channelWidthMhz;

  /// WiFi generation label, e.g. "802.11ax (WiFi 6)", null when unknown.
  final String? standard;
}

/// The outcome of one access-point scan.
class ApScanResult {
  const ApScanResult({
    required this.status,
    this.accessPoints = const <ApSnapshot>[],
    this.reason,
  });

  final ApScanStatus status;
  final List<ApSnapshot> accessPoints;

  /// Why the scan could not run, verbatim enough to show the user.
  final String? reason;

  bool get isOk => status == ApScanStatus.ok;
}

/// Reads nearby access points from the WiFi radio.
///
/// Android only: the `wifi_scan` iOS plugin is a deliberate stub (Apple forbids
/// access-point scanning), so on iOS this returns
/// [ApScanStatus.unsupportedPlatform] rather than an empty "all clear".
class AccessPointScanner {
  const AccessPointScanner();

  /// True when the current platform can scan access points at all.
  bool get isSupported => Platform.isAndroid;

  /// Triggers a fresh scan when the OS allows one and returns the access
  /// points. A throttled `startScan()` is not a failure: Android caps
  /// foreground scans at 4 per 2 minutes and still serves the cached results
  /// from the last successful scan, so a `false` means "use cached".
  Future<ApScanResult> scan() async {
    if (!Platform.isAndroid) {
      return const ApScanResult(
        status: ApScanStatus.unsupportedPlatform,
        reason: 'Apple does not permit access-point scanning on iOS.',
      );
    }

    try {
      // The permission state is not re-read here: ScanPermissionGate is the
      // one place that asks, and wifi_scan's own canGetScannedResults()
      // reports a missing permission or a disabled location service in the
      // switch below. Two readers of the same fact is how they drift apart.
      final canStart =
          await WiFiScan.instance.canStartScan(askPermissions: false);
      if (canStart == CanStartScan.yes) {
        // Throttled or not, the cached results are still usable below.
        await WiFiScan.instance.startScan();
      }

      final canGet =
          await WiFiScan.instance.canGetScannedResults(askPermissions: false);
      switch (canGet) {
        case CanGetScannedResults.yes:
          break;
        case CanGetScannedResults.noLocationPermissionRequired:
        case CanGetScannedResults.noLocationPermissionDenied:
        case CanGetScannedResults.noLocationPermissionUpgradeAccuracy:
          return const ApScanResult(
            status: ApScanStatus.permissionDenied,
            reason: 'Precise location permission is required to read '
                'access-point security data.',
          );
        case CanGetScannedResults.noLocationServiceDisabled:
          return const ApScanResult(
            status: ApScanStatus.locationServiceDisabled,
            reason: 'Location services are switched off device-wide.',
          );
        case CanGetScannedResults.notSupported:
          return const ApScanResult(
            status: ApScanStatus.unsupportedPlatform,
            reason: 'This device does not support access-point scanning.',
          );
      }

      final raw = await WiFiScan.instance.getScannedResults();
      return ApScanResult(
        status: ApScanStatus.ok,
        accessPoints: raw.map(_toSnapshot).toList(growable: false),
      );
    } catch (e) {
      return ApScanResult(
        status: ApScanStatus.unavailable,
        reason: 'Access-point scan failed: $e',
      );
    }
  }

  /// Finds the access point whose BSSID matches the connected radio address.
  ///
  /// Matching is on BSSID, never SSID: the scan result's SSID is unquoted while
  /// `NetworkInfo.getWifiName()` returns Android's quoted form. Returns null
  /// when nothing matches — a stale or redacted scan must report "unknown",
  /// never fall back to a default.
  static ApSnapshot? matchByBssid(
    List<ApSnapshot> accessPoints,
    String? connectedBssid,
  ) {
    final target = normaliseBssid(connectedBssid);
    if (target == null) return null;
    for (final ap in accessPoints) {
      if (ap.bssid == target) return ap;
    }
    return null;
  }

  /// Lower-cases and unquotes a BSSID, pads each octet to two digits (iOS
  /// drops leading zeros, so `a4:2b:b0:1:2:3` must match `a4:2b:b0:01:02:03`),
  /// and returns null for the redacted literal Android emits when it will not
  /// disclose the real one.
  static String? normaliseBssid(String? bssid) {
    if (bssid == null) return null;
    var clean = bssid.replaceAll('"', '').trim().toLowerCase();
    final octets = clean.split(':');
    if (octets.length == 6 &&
        octets.every((o) => o.isNotEmpty && o.length <= 2)) {
      clean = octets.map((o) => o.padLeft(2, '0')).join(':');
    }
    if (clean.isEmpty || clean == _kRedactedBssid) return null;
    return clean;
  }

  static ApSnapshot _toSnapshot(WiFiAccessPoint ap) => ApSnapshot(
        // ScanResult.SSID is never quoted (only WifiInfo's is), so a quote
        // here is part of the name and must survive for the name match.
        ssid: ap.ssid,
        bssid: ap.bssid.toLowerCase(),
        capabilities: ap.capabilities,
        level: ap.level,
        frequency: ap.frequency,
        channelWidthMhz: _widthMhz(ap.channelWidth),
        standard: _standardLabel(ap.standard),
      );

  // Note the package's own misspelling: `unkown`, not `unknown`.
  static int? _widthMhz(WiFiChannelWidth? width) => switch (width) {
        WiFiChannelWidth.mhz20 => 20,
        WiFiChannelWidth.mhz40 => 40,
        WiFiChannelWidth.mhz80 => 80,
        WiFiChannelWidth.mhz160 => 160,
        WiFiChannelWidth.mhz80Plus80 => 160,
        WiFiChannelWidth.unkown => null,
        null => null,
      };

  static String? _standardLabel(WiFiStandards standard) => switch (standard) {
        WiFiStandards.legacy => '802.11a/b/g',
        WiFiStandards.n => '802.11n (WiFi 4)',
        WiFiStandards.ac => '802.11ac (WiFi 5)',
        WiFiStandards.ax => '802.11ax (WiFi 6)',
        WiFiStandards.ad => '802.11ad',
        WiFiStandards.unkown => null,
      };
}
