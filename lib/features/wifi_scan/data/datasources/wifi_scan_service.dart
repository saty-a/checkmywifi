import 'dart:io';

import 'package:injectable/injectable.dart';
import 'package:network_info_plus/network_info_plus.dart';

import '../../../../core/error/exceptions.dart';
import '../../domain/entities/scan_permission.dart';
import '../../domain/entities/security_check.dart';
import '../../domain/entities/wifi_info.dart';
import '../../domain/repositories/scan_permission_gate.dart';
import '../../domain/security_resolver.dart';
import '../../domain/usecases/calculate_security_score_usecase.dart';
import '../../domain/wifi_capability_parser.dart';
import '../models/security_check_model.dart';
import '../models/wifi_info_model.dart';
import 'access_point_scanner.dart';
import 'network_probe_service.dart';

/// Android returns this literal instead of the SSID when it will not disclose
/// one. It is not a network name.
const _kUnknownSsidLiteral = '<unknown ssid>';

/// What the user is told when the radio read is blocked by permission. The
/// onboarding copy promises exactly this behaviour, so the two must agree.
const _kPermissionDeniedReason =
    'Location permission denied — the network name and the access point\'s '
    'security settings cannot be read. Every check that does not need the '
    'radio still ran.';

const _kLocationServiceOffReason =
    'Location is switched off on this device — Android will not release the '
    'network name or the access point\'s security settings. Every check that '
    'does not need the radio still ran.';

/// One complete set of measurements taken from the device.
class NetworkMeasurement {
  const NetworkMeasurement({required this.wifiInfo, required this.checks});

  final WifiInfoModel wifiInfo;
  final List<SecurityCheckModel> checks;
}

/// Platform data source that measures the connected network.
///
/// Nothing here is defaulted: every value is read from the radio, the
/// interface list or a live probe, and anything that could not be measured is
/// reported as unavailable — with the reason it could not be — rather than
/// guessed.
@lazySingleton
class WifiScanService {
  WifiScanService(this._permissions)
      : _networkInfo = NetworkInfo(),
        _scanner = const AccessPointScanner(),
        _probes = NetworkProbeService();

  final ScanPermissionGate _permissions;
  final NetworkInfo _networkInfo;
  final AccessPointScanner _scanner;
  final NetworkProbeService _probes;

  /// Takes every measurement the device can actually make, sharing one
  /// access-point scan between the security type, the encryption check and the
  /// evil-twin heuristic.
  ///
  /// A refused location permission degrades the scan, it does not abort it:
  /// the five path probes touch no permission-gated API, no radio data and no
  /// SSID, so they run regardless and only the two radio-derived checks come
  /// back unavailable. The scorer excludes a permission-caused unavailable
  /// from both sides of the ratio, so such a device is scored out of 55
  /// exactly like an iPhone instead of being handed a dead end.
  Future<NetworkMeasurement> measure() async {
    // Started before the permission is even looked at, so a denial cannot
    // cost the user five real measurements.
    final probesFuture = Future.wait(<Future<SecurityCheckModel>>[
      _probes.checkCaptivePortal().then((probe) => probe.check),
      _probes.checkDnsIntegrity(),
      _probes.checkTlsCertificate(),
      _probes.checkLatency(),
      _probes.checkVpnTunnel(),
    ]);

    final radio = await _readRadio();
    final probeResults = await probesFuture;

    return NetworkMeasurement(
      wifiInfo: radio.wifiInfo,
      checks: <SecurityCheckModel>[
        checkEncryption(radio.scan, radio.wifiInfo),
        detectEvilTwin(radio.scan, radio.wifiInfo),
        ...probeResults,
      ],
    );
  }

  /// Reads the radio when it is allowed to, and says exactly why not when it
  /// is not. Never throws for a permission problem — that is a degraded scan,
  /// not a failed one.
  Future<({ApScanResult scan, WifiInfoModel wifiInfo})> _readRadio() async {
    final permission = await _permissions.read();

    if (!permission.granted) {
      final serviceOff =
          permission.problem == ScanPermissionProblem.serviceOff;
      final scan = ApScanResult(
        status: serviceOff
            ? ApScanStatus.locationServiceDisabled
            : ApScanStatus.permissionDenied,
        reason:
            serviceOff ? _kLocationServiceOffReason : _kPermissionDeniedReason,
      );
      // The identity fields are read anyway: Android still discloses the IP
      // and the gateway without location permission, and a real address beats
      // a blank card. Nothing is required to be there.
      return (
        scan: scan,
        wifiInfo: await _buildWifiInfo(scan, requireIdentity: false),
      );
    }

    final scan = await _scanner.scan();
    return (scan: scan, wifiInfo: await _buildWifiInfo(scan));
  }

  /// Reads the connected network's identity and, when the radio was readable,
  /// its real security settings.
  ///
  /// [requireIdentity] is false on the degraded path: with location refused
  /// there may be no SSID, no BSSID and no IP to read, and that is a known
  /// state to report rather than a scan failure.
  Future<WifiInfoModel> _buildWifiInfo(
    ApScanResult scan, {
    bool requireIdentity = true,
  }) async {
    try {
      final rawSsid = await _networkInfo.getWifiName();
      final rawBssid = await _networkInfo.getWifiBSSID();
      final ip = await _networkInfo.getWifiIP();
      final gateway = await _networkInfo.getWifiGatewayIP();
      // Android initialises the submask to "" and swallows the exception, so an
      // empty string means "unavailable" exactly as null does.
      final submask = await _networkInfo.getWifiSubmask();

      final ssid = _cleanSsid(rawSsid);
      final bssid = AccessPointScanner.normaliseBssid(rawBssid);

      if (requireIdentity && ssid == null && bssid == null && ip == null) {
        throw const ScanException(
            'Not connected to a Wi-Fi network. Please connect and try again.');
      }

      final matched =
          AccessPointScanner.matchByBssid(scan.accessPoints, bssid);

      return WifiInfoModel.from(
        ssid: ssid,
        bssid: bssid,
        ipAddress: ip,
        gatewayIp: (gateway == null || gateway.isEmpty) ? null : gateway,
        subnetMask: (submask == null || submask.isEmpty) ? null : submask,
        matchedAp: matched,
        security: SecurityResolver.resolve(
          advertised: matched == null
              ? null
              : WifiCapabilityParser.parse(matched.capabilities),
        ),
        securityUnavailableReason:
            matched == null ? _securityUnavailableReason(scan, bssid) : null,
      );
    } on ScanException {
      rethrow;
    } catch (e) {
      if (!requireIdentity) {
        // The degraded path has already lost the radio; losing the address
        // read too is still a reportable state, not a reason to throw away
        // the five probes that did run.
        return WifiInfoModel(
          securityUnavailableReason: scan.reason ??
              'The network details could not be read from this device: $e',
        );
      }
      throw ScanException('Failed to retrieve WiFi info: $e');
    }
  }

  /// Says precisely why the security type could not be read, so the UI can
  /// print the real reason instead of a verdict.
  String _securityUnavailableReason(ApScanResult scan, String? bssid) {
    switch (scan.status) {
      case ApScanStatus.unsupportedPlatform:
        return Platform.isIOS
            ? 'Unavailable on iOS — Apple does not expose the security '
                'settings of the network you are joined to.'
            : scan.reason ??
                'Access-point scanning is not supported on this device.';
      case ApScanStatus.permissionDenied:
      case ApScanStatus.locationServiceDisabled:
      case ApScanStatus.unavailable:
        return scan.reason ?? 'Access-point data could not be read.';
      case ApScanStatus.ok:
        if (bssid == null) {
          return 'The device did not disclose this network\'s BSSID, so its '
              'access point could not be identified among the '
              '${scan.accessPoints.length} scanned.';
        }
        return 'None of the ${scan.accessPoints.length} scanned access points '
            'matched BSSID $bssid, so the security type is unknown.';
    }
  }

  /// Why a radio-derived check could not run, as the scorer needs it.
  ///
  /// Only a platform or permission limit may be excluded from the score. A
  /// stale or unmatched scan is a limit of this device's radio data rather
  /// than evidence about the network, so it counts as a platform cause too.
  static UnavailableCause _causeOf(ApScanResult scan) => switch (scan.status) {
        ApScanStatus.unsupportedPlatform => UnavailableCause.platform,
        ApScanStatus.permissionDenied ||
        ApScanStatus.locationServiceDisabled =>
          UnavailableCause.permission,
        ApScanStatus.unavailable => UnavailableCause.platform,
        ApScanStatus.ok => UnavailableCause.platform,
      };

  /// Android wraps the SSID in double quotes and substitutes
  /// `<unknown ssid>` when it will not disclose it. Returns null for every
  /// unusable form: the presentation layer decides what to show instead, so an
  /// invented name never flows into stored history.
  static String? _cleanSsid(String? raw) {
    if (raw == null) return null;
    final clean = raw.replaceAll('"', '').trim();
    if (clean.isEmpty || clean == _kUnknownSsidLiteral) return null;
    return clean;
  }

  // ---------------------------------------------------------------------
  // Radio-derived checks
  // ---------------------------------------------------------------------

  /// Grades the link encryption from the capabilities string the access point
  /// actually advertised. There is no literal verdict here: when the
  /// capabilities could not be read the check is unavailable, carrying the
  /// cause that stopped it.
  ///
  /// The graded share of the encryption weight travels on the check itself, so
  /// the scorer and the report card read one value instead of each deriving
  /// its own from the tier and having to agree.
  SecurityCheckModel checkEncryption(ApScanResult scan, WifiInfoModel info) {
    const name = 'Encryption';

    if (info.securityTier == WifiSecurityTier.unknown) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.encryption,
        name: name,
        cause: _causeOf(scan),
        detail: info.securityUnavailableReason ??
            'The link encryption could not be measured on this device.',
      );
    }

    final pmfLine = switch (info.pmf) {
      PmfState.requiredByAp => 'PMF required',
      PmfState.capable => 'PMF capable',
      PmfState.absent => 'PMF absent, so deauthentication attacks are possible',
      PmfState.unknown => 'PMF unknown',
    };
    final radio = <String>[
      if (info.band != null) info.band!,
      if (info.channel != null) 'channel ${info.channel}',
      if (info.signalDbm != null)
        '${info.signalDbm} dBm '
            '(${WifiCapabilityParser.signalQualityOf(info.signalDbm!)})',
    ].join(', ');

    final summary = '${info.securityType} with cipher ${info.cipher}, '
        '$pmfLine. Read from the access point\'s advertised capabilities '
        '"${info.capabilitiesRaw}"'
        '${radio.isEmpty ? '' : ' on $radio'}.';

    final weak = switch (info.securityTier) {
      WifiSecurityTier.open ||
      WifiSecurityTier.oweTransition ||
      WifiSecurityTier.wep ||
      WifiSecurityTier.wpa =>
        true,
      _ => false,
    };

    return SecurityCheckModel(
      kind: SecurityCheckKind.encryption,
      name: name,
      status: weak ? SecurityCheckStatus.failed : SecurityCheckStatus.passed,
      // Non-null here: encryptionCreditOf returns null only for the unknown
      // tier, which returned above.
      credit:
          CalculateSecurityScoreUseCase.encryptionCreditOf(info.securityTier),
      detail: summary,
    );
  }

  /// Real evil-twin heuristic over the scanned access points.
  ///
  /// It fails only on signals an attacker produces and an ordinary router does
  /// not. Every dual-band router and every mesh node advertises one SSID from
  /// two or more BSSIDs — the 2.4 GHz and 5 GHz radios have different
  /// addresses, usually the same manufacturer prefix with the last octet
  /// incremented — so a plain BSSID count flagged most homes and offices as an
  /// evil twin and took the whole 15-point weight off them.
  ///
  /// The three signals that actually indicate one:
  /// 1. one access point open (or OWE-transition) while another is encrypted;
  /// 2. BSSIDs whose manufacturer prefix (OUI, the first three octets)
  ///    differs, which one router's own radios never do;
  /// 3. a management-frame-protection downgrade — `[MFPR]` on one and absent
  ///    on another — which is how the deauthentication step is set up.
  ///
  /// Same-prefix radios with matching security settings are one router, and
  /// are reported as a pass with their bands listed. On iOS there is no
  /// access-point list at all, so the check reports unavailable.
  SecurityCheckModel detectEvilTwin(ApScanResult scan, WifiInfoModel info) {
    const name = 'Evil Twin';

    if (!scan.isOk) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        cause: _causeOf(scan),
        detail: scan.reason ??
            'Nearby access points could not be listed, so duplicate '
                'networks could not be checked.',
      );
    }

    final ssid = info.ssid;
    if (ssid == null) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        cause: _causeOf(scan),
        detail: 'The connected network name could not be read, so its '
            'duplicates could not be looked for.',
      );
    }

    final twins =
        scan.accessPoints.where((ap) => ap.ssid == ssid).toList(growable: false);
    if (twins.isEmpty) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        cause: UnavailableCause.platform,
        detail: 'The scan of ${scan.accessPoints.length} access points did '
            'not include "$ssid" — the cached results are stale, so '
            'duplicates could not be checked.',
      );
    }

    final parses = <String, CapabilityParse>{
      for (final ap in twins)
        ap.bssid: WifiCapabilityParser.parse(ap.capabilities),
    };
    final bssids = twins.map((ap) => ap.bssid).toSet();
    final ouis = bssids.map(_ouiOf).toSet();
    final tiers = parses.values.map((p) => p.tier).toSet();

    final hasOpen = tiers.contains(WifiSecurityTier.open) ||
        tiers.contains(WifiSecurityTier.oweTransition);
    final hasSecured = tiers.any((t) =>
        t != WifiSecurityTier.open &&
        t != WifiSecurityTier.oweTransition &&
        t != WifiSecurityTier.unknown);

    final pmfStates = parses.values.map((p) => p.pmf).toSet();
    final pmfDowngrade = pmfStates.contains(PmfState.requiredByAp) &&
        pmfStates.contains(PmfState.absent);

    final described = twins
        .map((ap) => '${ap.bssid} ${parses[ap.bssid]!.label} '
            '${WifiCapabilityParser.bandOf(ap.frequency) ?? '${ap.frequency} MHz'} '
            '${ap.level} dBm')
        .join('; ');

    final reasons = <String>[
      if (hasOpen && hasSecured)
        'one of them is open while another is encrypted',
      if (ouis.length > 1)
        'their hardware prefixes differ (${ouis.join(', ')}), so they are not '
            'the radios of one router',
      if (pmfDowngrade)
        'one requires management-frame protection while another does not offer '
            'it at all, which is how a deauthentication attack is set up',
    ];

    if (reasons.isNotEmpty) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        status: SecurityCheckStatus.failed,
        detail: '"$ssid" is advertised by ${bssids.length} access points: '
            '$described. Flagged because ${reasons.join('; and ')}.',
      );
    }

    if (bssids.length > 1) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        status: SecurityCheckStatus.passed,
        detail: '"$ssid" is advertised by ${bssids.length} access points that '
            'share one hardware prefix (${ouis.first}) and the same security '
            'settings: $described. That is one dual-band or mesh router, not '
            'a duplicate network.',
      );
    }

    final only = twins.first;
    return SecurityCheckModel(
      kind: SecurityCheckKind.evilTwin,
      name: name,
      status: SecurityCheckStatus.passed,
      detail: '"$ssid" is advertised by exactly one access point '
          '(${only.bssid}, ${only.level} dBm) among the '
          '${scan.accessPoints.length} scanned.',
    );
  }

  /// The first three octets of a BSSID: the manufacturer prefix. One router's
  /// radios share it; two different devices almost never do.
  static String _ouiOf(String bssid) =>
      bssid.length >= 8 ? bssid.substring(0, 8) : bssid;
}
