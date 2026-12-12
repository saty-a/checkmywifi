import '../../domain/entities/wifi_info.dart';
import '../../domain/security_resolver.dart';
import '../../domain/wifi_capability_parser.dart';
import '../datasources/access_point_scanner.dart';

class WifiInfoModel extends WifiInfo {
  const WifiInfoModel({
    super.ssid,
    super.bssid,
    super.ipAddress,
    super.gatewayIp,
    super.subnetMask,
    super.securityType,
    super.isSecured,
    super.cipher,
    super.securityTier = WifiSecurityTier.unknown,
    super.securitySource = SecuritySource.none,
    super.pmf = PmfState.unknown,
    super.capabilitiesRaw,
    super.signalDbm,
    super.frequencyMhz,
    super.channel,
    super.band,
    super.channelWidthMhz,
    super.standard,
    super.wpsAdvertised,
    super.offersTkip,
    super.securityVersionReported,
    super.privateDnsActive,
    super.privateDnsServer,
    super.probePath,
    super.securityUnavailableReason,
  });

  /// This model with the path the probes travelled over recorded.
  WifiInfoModel withProbePath(ProbePath? path) => WifiInfoModel(
        ssid: ssid,
        bssid: bssid,
        ipAddress: ipAddress,
        gatewayIp: gatewayIp,
        subnetMask: subnetMask,
        securityType: securityType,
        isSecured: isSecured,
        cipher: cipher,
        securityTier: securityTier,
        securitySource: securitySource,
        pmf: pmf,
        capabilitiesRaw: capabilitiesRaw,
        signalDbm: signalDbm,
        frequencyMhz: frequencyMhz,
        channel: channel,
        band: band,
        channelWidthMhz: channelWidthMhz,
        standard: standard,
        wpsAdvertised: wpsAdvertised,
        offersTkip: offersTkip,
        securityVersionReported: securityVersionReported,
        privateDnsActive: privateDnsActive,
        privateDnsServer: privateDnsServer,
        probePath: path,
        securityUnavailableReason: securityUnavailableReason,
      );

  /// Builds the model from the identity fields, the resolved security and
  /// whatever radio figures were actually read.
  ///
  /// [security] already combines what the connection negotiated with what the
  /// matched access point advertises; when neither could be read it is
  /// unknown, the security fields stay null and [securityUnavailableReason]
  /// says why — nothing is defaulted.
  ///
  /// Radio figures come from the matched scan result when there is one, and
  /// otherwise from the connection itself ([connectionRssi],
  /// [connectionFrequencyMhz], [connectionStandard]), which Android reports
  /// even when the throttled scan cache does not contain this access point.
  factory WifiInfoModel.from({
    required String? ssid,
    required String? bssid,
    required String? ipAddress,
    required String? gatewayIp,
    required String? subnetMask,
    required ApSnapshot? matchedAp,
    required ResolvedSecurity security,
    required String? securityUnavailableReason,
    int? connectionRssi,
    int? connectionFrequencyMhz,
    String? connectionStandard,
    bool? privateDnsActive,
    String? privateDnsServer,
    ProbePath? probePath,
  }) {
    final known = !security.isUnknown;
    final frequency = matchedAp?.frequency ?? connectionFrequencyMhz;

    return WifiInfoModel(
      ssid: ssid,
      bssid: bssid,
      ipAddress: ipAddress,
      gatewayIp: gatewayIp,
      subnetMask: subnetMask,
      securityType: known ? security.label : null,
      isSecured: switch (security.tier) {
        WifiSecurityTier.unknown => null,
        WifiSecurityTier.open || WifiSecurityTier.oweTransition => false,
        _ => true,
      },
      cipher: known ? security.cipher : null,
      securityTier: security.tier,
      securitySource: security.source,
      pmf: security.pmf,
      capabilitiesRaw: security.capabilitiesRaw,
      signalDbm: matchedAp?.level ?? connectionRssi,
      frequencyMhz: frequency,
      channel: frequency == null ? null : WifiCapabilityParser.channelOf(frequency),
      band: frequency == null ? null : WifiCapabilityParser.bandOf(frequency),
      channelWidthMhz: matchedAp?.channelWidthMhz,
      standard: matchedAp?.standard ?? connectionStandard,
      wpsAdvertised: security.wps,
      offersTkip: security.offersTkip,
      securityVersionReported: known ? security.versionReported : null,
      privateDnsActive: privateDnsActive,
      privateDnsServer: privateDnsServer,
      probePath: probePath,
      securityUnavailableReason: known ? null : securityUnavailableReason,
    );
  }
}
