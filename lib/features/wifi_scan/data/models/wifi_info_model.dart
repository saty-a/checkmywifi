import '../../domain/entities/wifi_info.dart';
import '../datasources/access_point_scanner.dart';
import '../../domain/wifi_capability_parser.dart';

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
    super.pmf = PmfState.unknown,
    super.capabilitiesRaw,
    super.signalDbm,
    super.frequencyMhz,
    super.channel,
    super.band,
    super.channelWidthMhz,
    super.standard,
    super.securityUnavailableReason,
  });

  /// Builds the model from the identity fields plus the matched access point.
  ///
  /// [matchedAp] is null whenever the radio data is genuinely unavailable: iOS
  /// (Apple forbids access-point scanning), a denied location permission, or a
  /// scan whose results contain no BSSID matching the connected one. In every
  /// one of those cases the security fields stay null and
  /// [WifiInfo.securityUnavailableReason] says why — nothing is defaulted.
  factory WifiInfoModel.from({
    required String? ssid,
    required String? bssid,
    required String? ipAddress,
    required String? gatewayIp,
    required String? subnetMask,
    required ApSnapshot? matchedAp,
    required String? securityUnavailableReason,
  }) {
    if (matchedAp == null) {
      return WifiInfoModel(
        ssid: ssid,
        bssid: bssid,
        ipAddress: ipAddress,
        gatewayIp: gatewayIp,
        subnetMask: subnetMask,
        securityUnavailableReason: securityUnavailableReason,
      );
    }

    final parse = WifiCapabilityParser.parse(matchedAp.capabilities);
    return WifiInfoModel(
      ssid: ssid,
      bssid: bssid,
      ipAddress: ipAddress,
      gatewayIp: gatewayIp,
      subnetMask: subnetMask,
      securityType: parse.tier == WifiSecurityTier.unknown ? null : parse.label,
      isSecured: parse.isSecured,
      cipher: parse.tier == WifiSecurityTier.unknown ? null : parse.cipher,
      securityTier: parse.tier,
      pmf: parse.pmf,
      capabilitiesRaw: parse.raw,
      signalDbm: matchedAp.level,
      frequencyMhz: matchedAp.frequency,
      channel: WifiCapabilityParser.channelOf(matchedAp.frequency),
      band: WifiCapabilityParser.bandOf(matchedAp.frequency),
      channelWidthMhz: matchedAp.channelWidthMhz,
      standard: matchedAp.standard,
      securityUnavailableReason: parse.tier == WifiSecurityTier.unknown
          ? 'The access point reported capabilities this device could not '
              'interpret: "${parse.raw}".'
          : null,
    );
  }
}
