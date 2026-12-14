/// What the operating system says about the current connection, read through
/// the `com.sun2.checkmywifi/connection` MethodChannel.
///
/// The native side lives in `android/app/src/main/kotlin/com/sun2/checkmywifi/
/// ConnectionReader.kt` and `ios/Runner/AppDelegate.swift`. Every field is
/// nullable: null means the platform could not say, and nothing downstream
/// may turn that into a value. Parsing is tolerant of missing keys and wrong
/// types, so a native side from an older build degrades to "unknown" instead
/// of throwing.
class ConnectionSnapshot {
  const ConnectionSnapshot({
    required this.platform,
    this.onWifi,
    this.ssid,
    this.bssid,
    this.securityTypeCode,
    this.sdkInt,
    this.rssi,
    this.frequencyMhz,
    this.linkSpeedMbps,
    this.wifiStandardCode,
    this.validated,
    this.captivePortal,
    this.privateDnsActive,
    this.privateDnsServer,
    this.dnsServers = const <String>[],
    this.defaultRoute,
    this.vpnActive,
    this.vpnEvidence,
    this.proxyKnown = false,
    this.httpProxy,
    this.pacUrl,
    this.locationAuthorization,
    this.preciseLocation,
    this.hotspotFetched,
    this.owePartners = const <String, String>{},
    this.errors = const <String>[],
  }) : unavailableReason = null;

  /// Nothing could be read: the channel is missing (tests, desktop) or threw.
  const ConnectionSnapshot.unavailable(String reason)
      : platform = null,
        onWifi = null,
        ssid = null,
        bssid = null,
        securityTypeCode = null,
        sdkInt = null,
        rssi = null,
        frequencyMhz = null,
        linkSpeedMbps = null,
        wifiStandardCode = null,
        validated = null,
        captivePortal = null,
        privateDnsActive = null,
        privateDnsServer = null,
        dnsServers = const <String>[],
        defaultRoute = null,
        vpnActive = null,
        vpnEvidence = null,
        proxyKnown = false,
        httpProxy = null,
        pacUrl = null,
        locationAuthorization = null,
        preciseLocation = null,
        hotspotFetched = null,
        owePartners = const <String, String>{},
        errors = const <String>[],
        unavailableReason = reason;

  factory ConnectionSnapshot.fromMap(Map<Object?, Object?> map) {
    return ConnectionSnapshot(
      platform: _string(map['platform']),
      onWifi: _bool(map['onWifi']),
      ssid: _string(map['ssid']),
      bssid: _string(map['bssid']),
      securityTypeCode: _int(map['securityTypeCode']),
      sdkInt: _int(map['sdkInt']),
      rssi: _int(map['rssi']),
      frequencyMhz: _int(map['frequencyMhz']),
      linkSpeedMbps: _int(map['linkSpeedMbps']),
      wifiStandardCode: _int(map['wifiStandardCode']),
      validated: _bool(map['validated']),
      captivePortal: _bool(map['captivePortal']),
      privateDnsActive: _bool(map['privateDnsActive']),
      privateDnsServer: _string(map['privateDnsServer']),
      dnsServers: _strings(map['dnsServers']),
      defaultRoute: _string(map['defaultRoute']),
      vpnActive: _bool(map['vpnActive']),
      vpnEvidence: _string(map['vpnEvidence']),
      proxyKnown: _bool(map['proxyKnown']) ?? false,
      httpProxy: _string(map['httpProxy']),
      pacUrl: _string(map['pacUrl']),
      locationAuthorization: _string(map['locationAuthorization']),
      preciseLocation: _bool(map['preciseLocation']),
      hotspotFetched: _bool(map['hotspotFetched']),
      owePartners: _bssidPairs(map['oweTransitions']),
      errors: _strings(map['errors']),
    );
  }

  /// "android" or "ios"; null when nothing was read.
  final String? platform;

  /// Whether a Wi-Fi network is connected right now.
  final bool? onWifi;

  /// Raw, as the OS reports it: Android quotes it and may say
  /// `<unknown ssid>`. Cleaned by the service, never shown raw.
  final String? ssid;

  /// Raw: Android reports `02:00:00:00:00:00` when it will not disclose it.
  final String? bssid;

  /// Android `WifiInfo.getCurrentSecurityType()` (API 31+) or iOS
  /// `NEHotspotNetwork.securityType.rawValue` (iOS 15+).
  final int? securityTypeCode;

  // ── Android ─────────────────────────────────────────────────────────────
  final int? sdkInt;
  final int? rssi;
  final int? frequencyMhz;
  final int? linkSpeedMbps;
  final int? wifiStandardCode;

  /// NET_CAPABILITY_VALIDATED on the Wi-Fi network: Android's own check that
  /// this network reaches the internet.
  final bool? validated;

  /// NET_CAPABILITY_CAPTIVE_PORTAL on the Wi-Fi network: Android's own
  /// captive-portal detection.
  final bool? captivePortal;
  final bool? privateDnsActive;
  final String? privateDnsServer;
  final List<String> dnsServers;

  // ── Both ────────────────────────────────────────────────────────────────
  /// What carries this app's traffic by default: "wifi", "cellular", "vpn",
  /// "ethernet" or "other". Android reads it from the default network's
  /// transports, iOS from the preferred interface of the default path.
  final String? defaultRoute;

  final bool? vpnActive;

  /// What the native side saw, in its own words, e.g. "active network has
  /// TRANSPORT_VPN" — quoted in the VPN check's detail.
  final String? vpnEvidence;

  /// False when the proxy configuration could not be read at all.
  final bool proxyKnown;

  /// "host:port" of an HTTP proxy configured for this network.
  final String? httpProxy;

  /// URL of a proxy auto-config (PAC) file configured for this network.
  final String? pacUrl;

  // ── iOS ─────────────────────────────────────────────────────────────────
  /// notDetermined, restricted, denied, authorizedWhenInUse, authorizedAlways.
  final String? locationAuthorization;

  /// False when the user granted only approximate location: iOS then hides
  /// the Wi-Fi details from every app.
  final bool? preciseLocation;

  /// Whether NEHotspotNetwork.fetchCurrent returned a network.
  final bool? hotspotFetched;

  /// Android 11+: for each scanned access point that carries an OWE
  /// Transition Mode element, the BSSID that element names as the other half
  /// of its Enhanced Open network. Keys and values are lower-cased BSSIDs.
  /// Empty when nothing was read, which is always the case on iOS and before
  /// Android 11.
  ///
  /// The element is unauthenticated: any radio can broadcast one naming any
  /// BSSID. The evil-twin check therefore only uses pairs that name each
  /// other, and even those only soften a finding, never clear it.
  final Map<String, String> owePartners;

  /// Non-fatal errors the native side hit, one line each.
  final List<String> errors;

  /// Why nothing could be read. Set only by [ConnectionSnapshot.unavailable].
  final String? unavailableReason;

  bool get isAndroid => platform == 'android';
  bool get isIos => platform == 'ios';

  static String? _string(Object? v) {
    if (v is! String) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }

  // NaN and infinity cannot be rounded (round() throws), and one bad number
  // must cost that field only, not the whole snapshot.
  static int? _int(Object? v) => switch (v) {
        final int i => i,
        final num n when n.isFinite => n.round(),
        _ => null,
      };

  static bool? _bool(Object? v) => v is bool ? v : null;

  static final RegExp _bssid = RegExp(r'^[0-9a-f]{2}(:[0-9a-f]{2}){5}$');

  /// `[{bssid, partner}, …]` as a map. Entries that are not two well-formed,
  /// different BSSIDs are dropped; a BSSID listed twice with two different
  /// partners is dropped altogether, because neither claim can be preferred.
  static Map<String, String> _bssidPairs(Object? v) {
    if (v is! List) return const <String, String>{};
    final out = <String, String>{};
    final conflicting = <String>{};
    for (final entry in v) {
      if (entry is! Map) continue;
      final own = _string(entry['bssid'])?.toLowerCase();
      final partner = _string(entry['partner'])?.toLowerCase();
      if (own == null || partner == null || own == partner) continue;
      if (!_bssid.hasMatch(own) || !_bssid.hasMatch(partner)) continue;
      final seen = out[own];
      if (seen != null && seen != partner) conflicting.add(own);
      out[own] = partner;
    }
    conflicting.forEach(out.remove);
    return Map.unmodifiable(out);
  }

  static List<String> _strings(Object? v) => v is List
      ? List.unmodifiable(v
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty))
      : const <String>[];
}
