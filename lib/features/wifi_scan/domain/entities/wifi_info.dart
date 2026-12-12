import 'package:equatable/equatable.dart';

enum WifiSecurityTier {
  unknown,
  open,
  oweTransition,
  owe,
  wep,
  wpa,
  wpa2,
  wpa2wpa3,
  wpa3,

  /// WPA, WPA2 or WPA3 Personal, without saying which. iOS reports a
  /// password-protected network this way, and Android reports a PSK
  /// connection this way when no scan result says which WPA version the
  /// access point uses. The link is encrypted; its exact grade is unknown, so
  /// it is never scored as if it were one particular version.
  personal,

  enterprise,
  enterprise192,
  wapi,
}

enum PmfState { unknown, absent, capable, requiredByAp }

/// Which network the path probes (captive portal, DNS, TLS, latency)
/// actually travelled over.
enum ProbePath {
  /// This Wi-Fi: Android bound the probes to it, or it was the default route.
  wifi,

  /// A VPN carried them: the checks describe the tunnel's path, not the
  /// Wi-Fi's own DNS and certificates.
  vpn,

  /// Another network, such as mobile data, carried them, so they say nothing
  /// about this Wi-Fi and are reported unavailable.
  otherNetwork,
}

/// Where the security type on a [WifiInfo] came from.
enum SecuritySource {
  /// Nothing could be read: the type is unknown.
  none,

  /// Parsed from the capabilities the access point advertises in a scan
  /// result. That is what the access point offers, not necessarily what this
  /// device negotiated with it.
  advertised,

  /// Reported by the operating system for the connection itself: Android's
  /// WifiInfo.getCurrentSecurityType() or iOS's NEHotspotNetwork.securityType.
  negotiated,
}

class WifiInfo extends Equatable {
  const WifiInfo({
    this.ssid,
    this.bssid,
    this.ipAddress,
    this.gatewayIp,
    this.subnetMask,
    this.securityType,
    this.isSecured,
    this.cipher,
    this.securityTier = WifiSecurityTier.unknown,
    this.securitySource = SecuritySource.none,
    this.pmf = PmfState.unknown,
    this.capabilitiesRaw,
    this.signalDbm,
    this.frequencyMhz,
    this.channel,
    this.band,
    this.channelWidthMhz,
    this.standard,
    this.wpsAdvertised,
    this.offersTkip,
    this.securityVersionReported,
    this.privateDnsActive,
    this.privateDnsServer,
    this.probePath,
    this.securityUnavailableReason,
  });

  final String? ssid;
  final String? bssid;
  final String? ipAddress;
  final String? gatewayIp;
  final String? subnetMask;
  final String? securityType;
  final bool? isSecured;
  final String? cipher;
  final WifiSecurityTier securityTier;
  final SecuritySource securitySource;
  final PmfState pmf;
  final String? capabilitiesRaw;
  final int? signalDbm;
  final int? frequencyMhz;
  final int? channel;
  final String? band;
  final int? channelWidthMhz;
  final String? standard;

  /// True when the access point advertises Wi-Fi Protected Setup in its scan
  /// result, false when a matched scan result showed it absent, null when no
  /// scan result was matched. WPS PIN mode can be brute-forced to recover the
  /// password; push-button mode cannot be told apart from it here.
  final bool? wpsAdvertised;

  /// True when the matched access point still offers the TKIP cipher beside
  /// (or instead of) a stronger one; null when no scan result was matched.
  /// With TKIP offered, broadcast and multicast frames on the network use it,
  /// because every client, including the legacy ones, must decrypt them.
  final bool? offersTkip;

  /// False when the system reported an 802.1X link without saying which WPA
  /// version it uses (Android's EAP type with no matching scan result, or
  /// iOS's "enterprise"), so a grade would be a guess. True when the version
  /// is known; null when the security type itself is unknown.
  final bool? securityVersionReported;

  /// Android only: whether Private DNS (DNS-over-TLS) is carrying this
  /// network's lookups. Null when the platform cannot say.
  final bool? privateDnsActive;

  /// The Private DNS hostname when the user set one (strict mode). Null in
  /// automatic mode, where Android does not name the server.
  final String? privateDnsServer;

  /// Which network the path probes travelled over; null when unknown.
  final ProbePath? probePath;

  final String? securityUnavailableReason;

  @override
  List<Object?> get props => [
        ssid,
        bssid,
        ipAddress,
        gatewayIp,
        subnetMask,
        securityType,
        isSecured,
        cipher,
        securityTier,
        securitySource,
        pmf,
        capabilitiesRaw,
        signalDbm,
        frequencyMhz,
        channel,
        band,
        channelWidthMhz,
        standard,
        wpsAdvertised,
        offersTkip,
        securityVersionReported,
        privateDnsActive,
        privateDnsServer,
        probePath,
        securityUnavailableReason,
      ];
}
