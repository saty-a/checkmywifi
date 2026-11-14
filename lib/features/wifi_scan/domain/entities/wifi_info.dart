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
  enterprise,
  enterprise192,
  wapi,
}

enum PmfState { unknown, absent, capable, requiredByAp }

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
    this.pmf = PmfState.unknown,
    this.capabilitiesRaw,
    this.signalDbm,
    this.frequencyMhz,
    this.channel,
    this.band,
    this.channelWidthMhz,
    this.standard,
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
  final PmfState pmf;
  final String? capabilitiesRaw;
  final int? signalDbm;
  final int? frequencyMhz;
  final int? channel;
  final String? band;
  final int? channelWidthMhz;
  final String? standard;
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
        pmf,
        capabilitiesRaw,
        signalDbm,
        frequencyMhz,
        channel,
        band,
        channelWidthMhz,
        standard,
        securityUnavailableReason,
      ];
}
