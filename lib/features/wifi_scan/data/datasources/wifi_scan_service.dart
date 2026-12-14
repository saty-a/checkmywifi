import 'package:flutter/foundation.dart' show visibleForTesting;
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
import '../models/connection_snapshot.dart';
import '../models/security_check_model.dart';
import '../models/wifi_info_model.dart';
import 'access_point_scanner.dart';
import 'connection_reader.dart';
import 'network_probe_service.dart';

/// Android returns this literal instead of the SSID when it will not disclose
/// one. It is not a network name.
const _kUnknownSsidLiteral = '<unknown ssid>';

/// What the user is told when the radio read is blocked by permission. The
/// onboarding copy promises exactly this behaviour, so the two must agree.
///
/// It says "precise" because that is what the gate checks: on Android a user
/// who chose Approximate did grant location, yet the scan list and the
/// network name still need the precise permission.
const _kPermissionDeniedReason =
    'Precise location was not granted — the network name and the access '
    'point\'s security settings cannot be read. Every check that does not '
    'need the radio still ran.';

const _kLocationServiceOffReason =
    'Location is switched off on this device — the network name and the '
    'access point\'s security settings cannot be read. Every check that '
    'does not need the radio still ran.';

const _kNotOnWifi = 'Not connected to a Wi-Fi network. Connect to the Wi-Fi '
    'you want to check, then scan again.';

/// A device clock this far from the network's time makes every certificate
/// look expired or not yet valid, whatever the network does.
const _kClockSkewLimit = Duration(hours: 24);

/// The longest any single probe may take before it is reported unavailable.
/// Each probe has its own timeouts; this outer budget is what guarantees the
/// repository's scan deadline can never throw away the measurements that did
/// finish because one probe stalled.
const _kProbeBudget = Duration(seconds: 14);

/// The longest the measurement between binding and release may take: the
/// probe budget plus room for the radio and connection reads, which run
/// alongside the probes. Bounding it here, inside the binding, means the
/// process is always released from the Wi-Fi even when some platform read
/// never returns; the repository's own deadline cannot do that, because it
/// abandons the measurement without unwinding it.
const _kMeasureDeadline = Duration(seconds: 20);

/// The longest a quick platform read may take: the permission state, the
/// interface list, and each address read behind the encryption check. They
/// answer in milliseconds. One that does not is reported as not measured, so
/// it cannot cost the scan the probes that did finish.
const _kReadBudget = Duration(seconds: 3);

/// The longest the access-point scan may take. Starting a scan and reading
/// its results is slower than the reads above. The worst case still fits the
/// measurement deadline: 4 s for the connection reader, then 3 + 8 + 3 s for
/// the permission, the scan and the address reads, is 18 of the 20 seconds.
const _kScanBudget = Duration(seconds: 8);

/// One complete set of measurements taken from the device.
class NetworkMeasurement {
  const NetworkMeasurement({required this.wifiInfo, required this.checks});

  final WifiInfoModel wifiInfo;
  final List<SecurityCheckModel> checks;
}

/// Platform data source that measures the connected network.
///
/// Nothing here is defaulted: every value is read from the operating system,
/// the radio, the interface list or a live probe, and anything that could not
/// be measured is reported as unavailable — with the reason it could not be —
/// rather than guessed.
@lazySingleton
class WifiScanService {
  WifiScanService(this._permissions)
      : _networkInfo = NetworkInfo(),
        _scanner = const AccessPointScanner(),
        _probes = NetworkProbeService(),
        _connection = const ConnectionReader();

  final ScanPermissionGate _permissions;
  final NetworkInfo _networkInfo;
  final AccessPointScanner _scanner;
  final NetworkProbeService _probes;
  final ConnectionReader _connection;

  /// Takes every measurement the device can actually make.
  ///
  /// The security type comes from the operating system's own account of this
  /// connection when it gives one (Android 12+, iOS 15+), refined by the
  /// access point's advertised capabilities from one shared scan, which also
  /// feeds the evil-twin heuristic.
  ///
  /// A refused location permission degrades the scan, it does not abort it:
  /// the path probes touch no permission-gated API, no radio data and no
  /// SSID, so they run regardless. Only being off Wi-Fi altogether stops the
  /// scan, because then every probe would be measuring the mobile network.
  Future<NetworkMeasurement> measure() async {
    // Android sends an app's traffic over mobile data while the Wi-Fi has a
    // captive portal or no validated internet, and every probe would then
    // describe the mobile network. Binding first makes them measure the
    // Wi-Fi; the binding is undone however the scan ends.
    final binding = await _connection.bindToWifi();
    try {
      return await _measure(binding).timeout(_kMeasureDeadline);
    } finally {
      if (binding.bound) await _connection.releaseWifiBinding();
    }
  }

  Future<NetworkMeasurement> _measure(WifiBinding binding) async {
    // Started before anything else is even looked at, so a denial cannot
    // cost the user the path measurements.
    final portalFuture = _probes.checkCaptivePortal().timeout(_kProbeBudget,
        onTimeout: () =>
            PortalProbe(_overBudget(SecurityCheckKind.captivePortal, 'Captive Portal')));
    final dnsFuture = _probes.checkDnsIntegrity().timeout(_kProbeBudget,
        onTimeout: () => _overBudget(SecurityCheckKind.dns, 'DNS Integrity'));
    final tlsFuture = _probes.checkTlsCertificate().timeout(_kProbeBudget,
        onTimeout: () => _overBudget(SecurityCheckKind.tls, 'TLS Certificate'));
    final latencyFuture = _probes.checkLatency().timeout(_kProbeBudget,
        onTimeout: () => _overBudget(SecurityCheckKind.latency, 'Latency'));
    final tunnelFuture = _probes
        .checkVpnTunnel()
        .timeout(_kReadBudget, onTimeout: vpnOverBudget);

    final connection = await _connection.read();
    final radio = await _readRadio(connection);

    final portal = await portalFuture;
    final dns = await dnsFuture;
    final tls = await tlsFuture;
    final latency = await latencyFuture;
    final tunnel = await tunnelFuture;

    final path = probePathOf(binding: binding, connection: connection);
    final wifiInfo = radio.wifiInfo.withProbePath(path);
    SecurityCheckModel routed(SecurityCheckModel probe) => switch (path) {
          ProbePath.vpn => offWifi(probe, 'vpn'),
          ProbePath.otherNetwork =>
            offWifi(probe, _routeOf(binding, connection)),
          ProbePath.wifi || null => probe,
        };

    return NetworkMeasurement(
      wifiInfo: wifiInfo,
      checks: <SecurityCheckModel>[
        checkEncryption(
          wifiInfo,
          unavailableCause: radio.encryptionCause,
          reportedBy: _platformName(connection),
        ),
        detectEvilTwin(
          radio.scan,
          wifiInfo,
          sdkInt: connection.sdkInt,
          owePartners: connection.owePartners,
        ),
        refinePortalWithOs(routed(portal.check), connection),
        annotateDnsWithPrivateDns(routed(dns), connection),
        adjustTlsForClockSkew(
          routed(tls),
          serverDate: portal.serverDate,
          deviceNow: DateTime.now().toUtc(),
        ),
        routed(latency),
        mergeVpnEvidence(tunnel, connection),
        checkProxy(connection),
      ],
    );
  }

  /// The VPN readout when the interface list never answered. Informational
  /// like every VPN result, with no verdict either way.
  @visibleForTesting
  static SecurityCheckModel vpnOverBudget() =>
      SecurityCheckModel.informational(
        kind: SecurityCheckKind.vpn,
        name: 'VPN Tunnel',
        present: null,
        detail: 'The interface list did not answer within '
            '${_kReadBudget.inSeconds} seconds — VPN state unknown.',
      );

  /// What the permission read reports when it did not answer, or failed.
  static const String permissionReadOverBudget =
      'The location permission could not be read — the network name '
      'and the access point\'s security settings cannot be read. Every check '
      'that does not need the radio still ran.';

  /// What the access-point scan reports when it never answered.
  @visibleForTesting
  static ApScanResult scanOverBudget() => ApScanResult(
        status: ApScanStatus.unavailable,
        reason: 'The access-point scan did not finish within '
            '${_kScanBudget.inSeconds} seconds, so the access point\'s '
            'security settings and its duplicates could not be read.',
      );

  /// [read]'s answer, or [onOver] when it has not come within [budget]. A read
  /// that throws is [onOver] too: a field that could not be read stays empty.
  static Future<T> _within<T>(
    Future<T> read,
    Duration budget,
    T Function() onOver,
  ) async {
    try {
      return await read.timeout(budget, onTimeout: onOver);
    } catch (_) {
      return onOver();
    }
  }

  static SecurityCheckModel _overBudget(SecurityCheckKind kind, String name) =>
      SecurityCheckModel.unavailable(
        kind: kind,
        name: name,
        cause: UnavailableCause.network,
        detail: 'The probe did not finish within ${_kProbeBudget.inSeconds} '
            'seconds, so this network accepted the connection but never '
            'completed it, or dropped it.',
      );

  /// Which network the path probes travelled over.
  ///
  /// On Android a successful binding means the Wi-Fi itself. Otherwise the
  /// default route decides: the probes followed it. SpotSafe does not bind on
  /// iOS. The system could (`IP_BOUND_IF`, or a required interface type in
  /// Network.framework), but the probes use plain dart:io sockets, so there
  /// the default route always decides; an unrecognised "other" interface is
  /// left unknown rather than guessed at.
  static ProbePath? probePathOf({
    required WifiBinding binding,
    required ConnectionSnapshot connection,
  }) {
    if (binding.bound) return ProbePath.wifi;
    final route = _routeOf(binding, connection);
    return switch (route) {
      'wifi' => ProbePath.wifi,
      'vpn' => ProbePath.vpn,
      'cellular' || 'ethernet' => ProbePath.otherNetwork,
      'other' when connection.isAndroid => ProbePath.otherNetwork,
      _ => null,
    };
  }

  /// The default route the probes followed: the one read while binding,
  /// else the connection snapshot's. A blank route is no reading at all, so
  /// it never outranks one that was actually read.
  static String? _routeOf(WifiBinding binding, ConnectionSnapshot connection) {
    final read = binding.defaultRoute?.trim();
    return (read == null || read.isEmpty) ? connection.defaultRoute : read;
  }

  /// A path probe that went through a VPN or over another network describes
  /// that path, not this Wi-Fi, so it is reported unavailable with what it
  /// saw. The Wi-Fi did not block it, so the cause is not the network.
  ///
  /// A probe that could not finish saw nothing, and its detail blames "this
  /// network", which would be the wrong one here, so it is left out.
  static SecurityCheckModel offWifi(SecurityCheckModel probe, String? route) {
    final String went;
    final String saw;
    if (route == 'vpn') {
      went = 'This probe went through your VPN, not straight over this Wi-Fi, '
          'so it tested the VPN\'s path, not the Wi-Fi.';
      saw = 'Through the VPN';
    } else {
      final over = switch (route) {
        'cellular' => 'mobile data',
        'ethernet' => 'a wired connection',
        _ => 'another network',
      };
      went = 'This probe travelled over $over, not this Wi-Fi, because the '
          'phone is not using the Wi-Fi for internet right now, so it says '
          'nothing about the Wi-Fi.';
      saw = 'Over $over';
    }
    return SecurityCheckModel.unavailable(
      kind: probe.kind,
      name: probe.name,
      cause: UnavailableCause.notOverWifi,
      detail: probe.unavailable ? went : '$went ($saw it found: ${probe.detail})',
    );
  }

  /// Reads the radio when it is allowed to, and says exactly why not when it
  /// is not. Never throws for a permission problem — that is a degraded scan,
  /// not a failed one.
  Future<
      ({
        ApScanResult scan,
        WifiInfoModel wifiInfo,
        UnavailableCause encryptionCause,
      })> _readRadio(ConnectionSnapshot connection) async {
    if (connection.onWifi == false) {
      throw const ScanException(_kNotOnWifi);
    }

    // Null when the read never answered: the scan goes on with the radio
    // reported as unavailable, like a refusal, but not blamed on one.
    final ScanPermission? permission = await _within<ScanPermission?>(
        _permissions.read(), _kReadBudget, () => null);

    if (permission == null || !permission.granted) {
      final stalled = permission == null;
      final serviceOff =
          permission?.problem == ScanPermissionProblem.serviceOff;
      // iOS never lets an app list access points, permission or not, so the
      // evil-twin check is a platform limit there, not a permission one.
      final scan = connection.isIos
          ? await _scanWithinBudget()
          : ApScanResult(
              status: stalled
                  ? ApScanStatus.unavailable
                  : serviceOff
                      ? ApScanStatus.locationServiceDisabled
                      : ApScanStatus.permissionDenied,
              reason: stalled
                  ? permissionReadOverBudget
                  : serviceOff
                      ? _kLocationServiceOffReason
                      : _kPermissionDeniedReason,
            );
      // The identity fields are read anyway: Android still discloses the IP
      // and the gateway without location permission, and Android 12+ still
      // reports the negotiated security type. Nothing is required to be there.
      final built =
          await _buildWifiInfo(scan, connection,
              requireIdentity: false, locationServiceOff: serviceOff);
      return (
        scan: scan,
        wifiInfo: built.info,
        encryptionCause: stalled
            ? UnavailableCause.platform
            : UnavailableCause.permission,
      );
    }

    final scan = await _scanWithinBudget();
    final built = await _buildWifiInfo(scan, connection);
    return (scan: scan, wifiInfo: built.info, encryptionCause: built.cause);
  }

  Future<ApScanResult> _scanWithinBudget() =>
      _within(_scanner.scan(), _kScanBudget, scanOverBudget);

  /// Reads the connected network's identity and its real security settings.
  ///
  /// [requireIdentity] is false on the degraded path: with location refused
  /// there may be no SSID, no BSSID and no IP to read, and that is a known
  /// state to report rather than a scan failure.
  Future<({WifiInfoModel info, UnavailableCause cause})> _buildWifiInfo(
    ApScanResult scan,
    ConnectionSnapshot connection, {
    bool requireIdentity = true,
    bool locationServiceOff = false,
  }) async {
    try {
      // Each read stands alone: one platform error loses that field, not the
      // whole scan and the probes that already finished.
      //
      // They are read side by side, each within its own budget: one that
      // never answers leaves its field empty and costs the scan three
      // seconds, not the sum of every read after it.
      final reads = await Future.wait(<Future<String?>>[
        _orNull(_networkInfo.getWifiName),
        _orNull(_networkInfo.getWifiBSSID),
        _orNull(_networkInfo.getWifiIP),
        _orNull(_networkInfo.getWifiGatewayIP),
        _orNull(_networkInfo.getWifiSubmask),
      ]);
      final rawSsid = reads[0];
      final rawBssid = reads[1];
      final ip = reads[2];
      final gateway = reads[3];
      // Android initialises the submask to "" and swallows the exception, so an
      // empty string means "unavailable" exactly as null does.
      final submask = reads[4];

      // The connection reader and network_info_plus read the same OS fields;
      // either one may be the one that got an answer.
      final ssid = cleanSsid(connection.ssid) ?? cleanSsid(rawSsid);
      final bssid = AccessPointScanner.normaliseBssid(connection.bssid) ??
          AccessPointScanner.normaliseBssid(rawBssid);

      // IPv4 alone is not evidence: an IPv6-only Wi-Fi has none, and iOS
      // reports only IPv4 here.
      if (requireIdentity &&
          connection.onWifi != true &&
          ssid == null &&
          bssid == null &&
          ip == null &&
          await _orNull(_networkInfo.getWifiIPv6) == null) {
        throw const ScanException(_kNotOnWifi);
      }

      final matched =
          AccessPointScanner.matchByBssid(scan.accessPoints, bssid);
      // The Android level decides whether a missing PMF flag means "absent"
      // (Android 14+ always prints it) or merely "not printed".
      final advertised = matched == null
          ? null
          : WifiCapabilityParser.parse(matched.capabilities,
              sdkInt: connection.sdkInt);
      final security = SecurityResolver.resolve(
        negotiated: negotiatedSecurityOf(connection),
        advertised: advertised,
      );

      final why = security.isUnknown
          ? whySecurityUnknown(
              scan: scan,
              connection: connection,
              bssid: bssid,
              advertised: advertised,
              locationServiceOff: locationServiceOff,
            )
          : null;

      return (
        info: WifiInfoModel.from(
          ssid: ssid,
          bssid: bssid,
          ipAddress: ip,
          gatewayIp: (gateway == null || gateway.isEmpty) ? null : gateway,
          subnetMask: (submask == null || submask.isEmpty) ? null : submask,
          matchedAp: matched,
          security: security,
          securityUnavailableReason: why?.reason,
          connectionRssi: validRssi(connection.rssi),
          connectionFrequencyMhz: validFrequency(connection.frequencyMhz),
          connectionStandard: standardLabelOf(connection.wifiStandardCode),
          privateDnsActive: connection.privateDnsActive,
          privateDnsServer: connection.privateDnsServer,
        ),
        cause: why?.cause ?? UnavailableCause.platform,
      );
    } on ScanException {
      rethrow;
    } catch (e) {
      if (!requireIdentity) {
        // The degraded path has already lost the radio; losing the address
        // read too is still a reportable state, not a reason to throw away
        // the probes that did run.
        return (
          info: WifiInfoModel(
            securityUnavailableReason: scan.reason ??
                'The network details could not be read from this device: $e',
          ),
          cause: UnavailableCause.permission,
        );
      }
      throw ScanException('Failed to retrieve WiFi info: $e');
    }
  }

  /// [read]'s answer, or null when it threw or did not answer within the
  /// budget.
  static Future<String?> _orNull(Future<String?> Function() read) async {
    try {
      return await read().timeout(_kReadBudget, onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  /// The platform's own report of what this connection negotiated, or null
  /// when it gave none.
  static NegotiatedSecurity? negotiatedSecurityOf(ConnectionSnapshot c) {
    if (c.isAndroid) return SecurityResolver.fromAndroidCode(c.securityTypeCode);
    if (c.isIos) return SecurityResolver.fromIosCode(c.securityTypeCode);
    return null;
  }

  /// Says precisely why the security type could not be read, and whether the
  /// obstacle was a permission (excluded from the score, and fixable by the
  /// user) or a limit of the platform.
  static ({String reason, UnavailableCause cause}) whySecurityUnknown({
    required ApScanResult scan,
    required ConnectionSnapshot connection,
    required String? bssid,
    required CapabilityParse? advertised,
    bool locationServiceOff = false,
  }) {
    if (advertised != null && advertised.tier == WifiSecurityTier.unknown) {
      return (
        reason: advertised.raw.trim().isEmpty
            ? 'The access point\'s scan result carried no security '
                'capabilities at all.'
            : 'The access point reported capabilities this device could '
                'not interpret: "${advertised.raw}".',
        cause: UnavailableCause.platform,
      );
    }

    if (connection.isIos) {
      // First, because while the device-wide switch is off iOS reports
      // "denied" for every app, and the app's own setting is the wrong place
      // to send the user.
      if (locationServiceOff) {
        return (
          reason: 'Location Services is switched off on this iPhone. iOS '
              'releases the Wi-Fi name and security type only to apps allowed '
              'to use location. Turn it on in Settings › Privacy & Security › '
              'Location Services.',
          cause: UnavailableCause.permission,
        );
      }
      switch (connection.locationAuthorization) {
        case 'denied':
        case 'restricted':
          return (
            reason: 'Location access is off for SpotSafe. iOS releases the '
                'Wi-Fi name and security type only to apps allowed to use '
                'location; SpotSafe never reads or stores where you are.',
            cause: UnavailableCause.permission,
          );
        case 'notDetermined':
          return (
            reason: 'Location access has not been granted yet. iOS releases '
                'the Wi-Fi name and security type only to apps allowed to use '
                'location.',
            cause: UnavailableCause.permission,
          );
      }
      if (connection.preciseLocation == false) {
        return (
          reason: 'Precise Location is off for SpotSafe. iOS hides the Wi-Fi '
              'details from apps with approximate location only. Turn on '
              'Precise Location in Settings › SpotSafe › Location.',
          cause: UnavailableCause.permission,
        );
      }
      if (connection.hotspotFetched == false) {
        return (
          reason: connection.onWifi == true
              ? 'iOS returned no details for the connected Wi-Fi although '
                  'location access is granted. This build is missing the '
                  'Access Wi-Fi Information entitlement.'
              : 'iOS reported no connected Wi-Fi network.',
          cause: UnavailableCause.platform,
        );
      }
      if (connection.securityTypeCode == 4) {
        return (
          reason: 'iOS reported this network\'s security type as unknown.',
          cause: UnavailableCause.platform,
        );
      }
      return (
        reason: connection.unavailableReason ??
            'iOS did not report this network\'s security type.',
        cause: UnavailableCause.platform,
      );
    }

    final reason = switch (scan.status) {
      ApScanStatus.unsupportedPlatform =>
        scan.reason ?? 'Access-point scanning is not supported on this device.',
      ApScanStatus.permissionDenied ||
      ApScanStatus.locationServiceDisabled ||
      ApScanStatus.unavailable =>
        scan.reason ?? 'Access-point data could not be read.',
      ApScanStatus.ok => bssid == null
          ? 'The device did not disclose this network\'s BSSID, so its access '
              'point could not be identified among the '
              '${scan.accessPoints.length} scanned.'
          : 'None of the ${scan.accessPoints.length} scanned access points '
              'matched BSSID $bssid, so the security type is unknown.',
    };
    // Only a code Android actually sent can be quoted: an older native build
    // or a failed read sends none, and then Android said nothing at all. Any
    // code that reaches here is -1 or one SpotSafe does not map.
    final code = connection.securityTypeCode;
    final osNote = !connection.isAndroid || code == null
        ? ''
        : code == -1
            ? ' Android also reported this connection\'s security type as '
                'unknown.'
            : ' Android reported security type code $code for this '
                'connection, which SpotSafe does not recognise.';
    return (reason: '$reason$osNote', cause: _causeOf(scan));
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
  static String? cleanSsid(String? raw) {
    if (raw == null) return null;
    var clean = raw.trim();
    if (clean.length >= 2 && clean.startsWith('"') && clean.endsWith('"')) {
      clean = clean.substring(1, clean.length - 1);
    }
    clean = clean.trim();
    if (clean.isEmpty || clean == _kUnknownSsidLiteral) return null;
    return clean;
  }

  /// Android reports -127 (INVALID_RSSI) when it has no reading.
  static int? validRssi(int? rssi) =>
      (rssi == null || rssi >= 0 || rssi <= -127) ? null : rssi;

  /// Android reports -1 when the frequency is unknown.
  static int? validFrequency(int? mhz) => (mhz == null || mhz <= 0) ? null : mhz;

  /// Android `ScanResult.WIFI_STANDARD_*` (API 30+), as WifiInfo reports it.
  static String? standardLabelOf(int? code) => switch (code) {
        1 => '802.11a/b/g',
        4 => '802.11n (WiFi 4)',
        5 => '802.11ac (WiFi 5)',
        6 => '802.11ax (WiFi 6)',
        7 => '802.11ad',
        8 => '802.11be (WiFi 7)',
        _ => null,
      };

  static String? _platformName(ConnectionSnapshot c) =>
      c.isAndroid ? 'Android' : (c.isIos ? 'iOS' : null);

  // ---------------------------------------------------------------------
  // Radio-derived checks
  // ---------------------------------------------------------------------

  /// Grades the link encryption from the resolved security type. There is no
  /// literal verdict here: when the type could not be read the check is
  /// unavailable, carrying the cause that stopped it.
  ///
  /// The graded share of the encryption weight travels on the check itself, so
  /// the scorer and the report card read one value instead of each deriving
  /// its own from the tier and having to agree. A "personal" type — encrypted,
  /// WPA version not reported — passes and is marked ungraded, because a grade
  /// for it would be a guess.
  SecurityCheckModel checkEncryption(
    WifiInfoModel info, {
    UnavailableCause unavailableCause = UnavailableCause.platform,
    String? reportedBy,
  }) {
    const name = 'Encryption';
    final tier = info.securityTier;

    if (tier == WifiSecurityTier.unknown) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.encryption,
        name: name,
        cause: unavailableCause,
        detail: info.securityUnavailableReason ??
            'The link encryption could not be measured on this device.',
      );
    }

    final reporter = reportedBy ?? 'the operating system';
    final pmfLine = switch (info.pmf) {
      PmfState.requiredByAp => 'PMF required',
      PmfState.capable => 'PMF capable',
      PmfState.absent => 'PMF absent, so deauthentication attacks are possible',
      PmfState.unknown => null,
    };
    final radio = <String>[
      ?info.band,
      if (info.channel != null) 'channel ${info.channel}',
      if (info.signalDbm != null)
        '${info.signalDbm} dBm '
            '(${WifiCapabilityParser.signalQualityOf(info.signalDbm!)})',
    ].join(', ');
    final source = switch (info.securitySource) {
      SecuritySource.negotiated => info.capabilitiesRaw == null
          ? 'Reported by $reporter for this connection'
          : 'Reported by $reporter for this connection and matched against '
              'the access point\'s advertised capabilities '
              '"${info.capabilitiesRaw}"',
      SecuritySource.advertised =>
        'Read from the access point\'s advertised capabilities '
            '"${info.capabilitiesRaw}"',
      SecuritySource.none => 'Source not recorded',
    };
    final facts = <String>[
      info.securityType ?? 'Unknown',
      if (info.cipher != null) 'cipher ${info.cipher}',
      ?pmfLine,
    ];
    final summary = '${facts.join(', ')}. $source'
        '${radio.isEmpty ? '' : ' on $radio'}.'
        '${info.wpsAdvertised == true ? ' The access point also advertises '
            'WPS.' : ''}';

    // Android reports WPA3 as types of its own (SAE, WPA3-Enterprise), so its
    // PSK and EAP types rule WPA3 out; iOS's types cover all three versions.
    final android = reportedBy == 'Android';
    if (tier == WifiSecurityTier.personal) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.encryption,
        name: name,
        status: SecurityCheckStatus.passed,
        ungraded: true,
        detail: '$summary The link is encrypted with a password, but '
            '$reporter does not say whether it is '
            '${android ? 'WPA or WPA2' : 'WPA, WPA2 or WPA3'}, so it is not '
            'graded.',
      );
    }

    if (tier == WifiSecurityTier.enterprise &&
        info.securityVersionReported == false) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.encryption,
        name: name,
        status: SecurityCheckStatus.passed,
        ungraded: true,
        detail: '$summary The link is encrypted and uses 802.1X sign-in, but '
            '$reporter does not say whether it is '
            '${android ? 'WPA- or WPA2-Enterprise' : 'WPA-, WPA2- or '
                'WPA3-Enterprise'}, so it is not graded.',
      );
    }

    final severity = switch (tier) {
      WifiSecurityTier.open ||
      WifiSecurityTier.oweTransition ||
      WifiSecurityTier.wep =>
        FindingSeverity.critical,
      WifiSecurityTier.wpa => FindingSeverity.warning,
      _ => null,
    };

    return SecurityCheckModel(
      kind: SecurityCheckKind.encryption,
      name: name,
      status: severity == null
          ? SecurityCheckStatus.passed
          : SecurityCheckStatus.failed,
      severity: severity,
      // Non-null here: encryptionCreditOf returns null only for the unknown
      // and personal tiers, which returned above. An access point that still
      // accepts TKIP protects broadcast frames with it, which costs credit.
      credit: CalculateSecurityScoreUseCase.encryptionCreditOf(
        tier,
        tkipOffered: info.offersTkip == true,
      ),
      detail: summary,
    );
  }

  /// Real evil-twin heuristic over the scanned access points.
  ///
  /// It fails only on signals an attacker produces and an ordinary router does
  /// not. Every dual-band router and every mesh node advertises one SSID from
  /// two or more BSSIDs, so a plain BSSID count would flag most homes.
  ///
  /// The set examined is every access point advertising the connected name,
  /// plus the connected access point itself found by BSSID: on a hidden
  /// network its own scan entry carries no name, and matching by name alone
  /// would then describe somebody else's access point as "the" network.
  ///
  /// A scan can miss the connected access point: it may predate the
  /// connection or miss a band. The security type the connection reported
  /// then stands in for that access point in the open-versus-encrypted
  /// comparison. When that type is unknown too, finding nothing among the
  /// other radios proves nothing about this one, so the check reports
  /// unavailable instead of passed.
  ///
  /// The signals, graded by how specific they are to an attack:
  /// 1. one access point open (or OWE-transition) while another is encrypted
  ///    — critical: a lookalike that needs no password is the classic trap;
  /// 2. a hidden network whose name a visible access point broadcasts —
  ///    critical when that one is open, a warning otherwise. While it scans,
  ///    Android asks for a saved hidden network by name, so that network's
  ///    own radios answer with the name and are listed named beside their
  ///    unnamed beacons. Radios that share the connected BSSID's manufacturer
  ///    prefix are taken as those siblings and left out. Android 12 and 13 may
  ///    keep only the named answer, and then the network looks visible here:
  ///    an encrypted clone of it passes, while signal 1 still catches an
  ///    open one;
  /// 3. a management-frame-protection downgrade, `[MFPR]` on one and absent
  ///    on another — a warning. Radios on 6 GHz and Enhanced Open radios are
  ///    left out, because the standard requires PMF there, so beside a WPA2
  ///    radio they look like a downgrade without being one; open radios have
  ///    no PMF to downgrade. "Absent" is only ever read on Android 14 and
  ///    later ([sdkInt]), which always prints the flags; earlier releases
  ///    omit them, and a missing flag there proves nothing.
  ///
  /// The two faces of an Enhanced Open network — an open access point for
  /// older devices and an encrypted one, often hidden, for devices with OWE —
  /// count as one network, never as an open lookalike of the encrypted one.
  /// The encrypted face carries the OWE Transition Mode element, except on
  /// 6 GHz: that band allows neither open networks nor transition mode, so a
  /// tri-band network runs OWE alone there under the same name. An open radio
  /// counts as a face only when it shares a manufacturer prefix with an
  /// encrypted face, directly or through a locally administered BSSID derived
  /// from it. An open radio of another manufacturer stays a lookalike, even
  /// beside an Enhanced Open radio it brought along: what counts is whether
  /// it belongs to the network this device joined.
  ///
  /// A venue that mixes brands breaks that rule: its open and encrypted
  /// halves share no prefix. [owePartners] holds what each radio's transition
  /// element says its other half is (Android 11 and later). When an open and
  /// an encrypted face name each other, the open one is the announced half
  /// and the finding drops from critical to a warning. It is not cleared:
  /// the element is unauthenticated, and whoever can forge the encrypted
  /// radio's beacon can forge the announcement in it. A one-sided claim
  /// changes nothing, because a clone can name the real radio but cannot
  /// make the real radio name the clone.
  ///
  /// Manufacturer prefixes that differ are reported but do not fail the
  /// check: a router plus an extender or mesh node of another brand does it
  /// too. Locally administered BSSIDs (guest networks, extra bands,
  /// randomised addresses) carry no manufacturer, so they are left out of
  /// that comparison. On iOS there is no access-point list at all, so the
  /// check reports unavailable.
  SecurityCheckModel detectEvilTwin(
    ApScanResult scan,
    WifiInfoModel info, {
    int? sdkInt,
    Map<String, String> owePartners = const <String, String>{},
  }) {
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

    final ssid = info.ssid?.trim();
    if (ssid == null || ssid.isEmpty) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        cause: _causeOf(scan),
        detail: 'The connected network name could not be read, so its '
            'duplicates could not be looked for.',
      );
    }

    // Android can list one radio twice: its beacon, which on a hidden network
    // carries no name, and its answer to the probe Android sends by name for
    // a saved hidden network. Android 10 and 11 keep both entries, 12 and 13
    // whichever arrived last, so every entry with the connected BSSID counts,
    // not just the first one.
    final bssid = AccessPointScanner.normaliseBssid(info.bssid);
    final own = scan.accessPoints
        .where((ap) => bssid != null && ap.bssid == bssid)
        .toList(growable: false);
    final connected = own.isEmpty
        ? null
        : own.firstWhere((ap) => ap.ssid.trim() == ssid,
            orElse: () => own.first);
    // One unnamed entry is enough: a beacon without the name proves that the
    // network hides it, and its named entry is only the answer to Android's
    // own probe. Where that answer replaced the beacon, the network cannot be
    // told apart from a visible one.
    final connectedHidden =
        connected != null && own.any((ap) => ap.ssid.trim().isEmpty);
    final named = scan.accessPoints
        .where((ap) => ap.ssid.trim() == ssid)
        .toList(growable: false);
    final twins = <ApSnapshot>[
      if (connected != null && !named.any((ap) => ap.bssid == connected.bssid))
        connected,
      ...named,
    ];

    if (twins.isEmpty) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        cause: UnavailableCause.platform,
        detail: 'None of the ${scan.accessPoints.length} scanned access points '
            'advertises "$ssid" or has this connection\'s BSSID. The scan may '
            'predate the connection or miss this access point, so duplicates '
            'could not be checked.',
      );
    }

    // Parsed once, with the Android level that decides whether a missing PMF
    // flag means "absent" or "not printed", so every finding below reads the
    // same interpretation of each access point.
    final parses = <String, CapabilityParse>{
      for (final ap in twins)
        ap.bssid: WifiCapabilityParser.parse(ap.capabilities, sdkInt: sdkInt),
    };
    CapabilityParse parseOf(ApSnapshot ap) => parses[ap.bssid]!;
    String describe(Iterable<ApSnapshot> aps) => aps
        .map((ap) => '${ap.bssid} ${parseOf(ap).label} '
            '${WifiCapabilityParser.bandOf(ap.frequency) ?? '${ap.frequency} MHz'} '
            '${ap.level} dBm')
        .join('; ');
    bool isOpen(WifiSecurityTier t) =>
        t == WifiSecurityTier.open || t == WifiSecurityTier.oweTransition;
    bool isEncrypted(WifiSecurityTier t) =>
        !isOpen(t) && t != WifiSecurityTier.unknown;
    bool on6GHz(int? mhz) =>
        mhz != null && WifiCapabilityParser.bandOf(mhz) == '6 GHz';
    // An Enhanced Open network is one network with two faces: an open BSS
    // that broadcasts the name for devices without OWE, and an encrypted BSS,
    // usually hidden, that OWE-capable devices join. In transition mode both
    // carry the OWE Transition Mode element. 6 GHz allows neither open
    // networks nor transition mode, so a tri-band network runs OWE alone
    // there, without the element, under the same name: on 6 GHz an OWE radio
    // is the encrypted face too.
    // Passpoint sign-up (OSEN) radios share the tier but are not Enhanced
    // Open, so they are nobody's encrypted face.
    bool isOweFace(ApSnapshot ap) =>
        parseOf(ap).tier == WifiSecurityTier.owe &&
        !parseOf(ap).raw.contains('OSEN') &&
        (parseOf(ap).oweTransitionMode || on6GHz(ap.frequency));

    // When the scan missed the connected access point, the security type the
    // connection reported stands in for it. Without a scan entry its
    // transition element cannot be read. On 6 GHz it needs none. Elsewhere, a
    // radio of the same installation that carries the element shows that the
    // network runs transition mode, whose encrypted face this device joined.
    final missing = connected == null && bssid != null;
    final ownFace = missing &&
        info.securityTier == WifiSecurityTier.owe &&
        (on6GHz(info.frequencyMhz) ||
            twins.any((ap) =>
                parseOf(ap).oweTransitionMode &&
                sameInstallation(ap.bssid, bssid)));

    // Every radio advertising this name that the comparison can use.
    final radios = [
      for (final ap in twins)
        (bssid: ap.bssid, tier: parseOf(ap).tier, face: isOweFace(ap)),
      if (missing) (bssid: bssid, tier: info.securityTier, face: ownFace),
    ];

    // An open radio is the open face of an Enhanced Open network only beside
    // an encrypted face of the same installation. An open radio of another
    // manufacturer stays an open lookalike, so a real open clone is still
    // caught.
    bool paired(String openBssid) =>
        radios.any((r) => r.face && sameInstallation(r.bssid, openBssid));
    final onFace = connected != null ? isOweFace(connected) : ownFace;

    // Two radios whose transition elements name each other. One-sided claims
    // do not count: a clone can point at the real radio, not the reverse.
    bool announced(String a, String b) =>
        owePartners[a] == b && owePartners[b] == a;
    // One network by the prefix rule, or by mutual announcement.
    bool sameOrAnnounced(String a, String b) =>
        sameInstallation(a, b) || announced(a, b);

    // The open half of the Enhanced Open network this device joined, when it
    // joined the encrypted half. Pairing with any other Enhanced Open radio
    // is not enough: an attacker can put one on the air next to an open
    // clone, and the pair would then excuse the clone.
    final ownBssid = connected?.bssid ?? bssid;
    bool isOwnOpenFace(String openBssid) =>
        onFace && ownBssid != null && sameInstallation(openBssid, ownBssid);

    // A hidden network does not broadcast its name, so a visible access point
    // using that name is not one of its radios — unless it shares the
    // connected BSSID's manufacturer prefix: those are the network's own
    // radios answering the probe Android sends by name for a saved hidden
    // network. That covers the open faces of an Enhanced Open network too,
    // which broadcast the name by design while the encrypted face hides it.
    if (connectedHidden && named.isNotEmpty) {
      // An open radio that the connected encrypted face names as its other
      // half, and that names it back, is left to the open-mix rule below,
      // which reports it as a warning.
      final clones = named
          .where((ap) =>
              !sameInstallation(ap.bssid, connected.bssid) &&
              !(isOweFace(connected) &&
                  isOpen(parseOf(ap).tier) &&
                  announced(ap.bssid, connected.bssid)))
          .toList(growable: false);
      if (clones.isNotEmpty) {
        final openClone = clones.any((ap) => isOpen(parseOf(ap).tier));
        return SecurityCheckModel.failed(
          kind: SecurityCheckKind.evilTwin,
          name: name,
          severity:
              openClone ? FindingSeverity.critical : FindingSeverity.warning,
          detail: 'This device is joined to the hidden network "$ssid" '
              '(${connected.bssid}), yet ${clones.length} access '
              'point${clones.length == 1 ? ' broadcasts' : 's broadcast'} '
              'that name visibly: ${describe(clones)}. A hidden network does not '
              'broadcast its name, so a visible one using it is a lookalike'
              '${openClone ? ' — and it needs no password' : ''}.',
        );
      }
    }

    final bssids = radios.map((r) => r.bssid).toSet();
    final tiers = radios.map((r) => r.tier).toSet();
    // Signal 1, radio by radio: an open radio beside an encrypted one is the
    // classic trap, but not beside an encrypted face of its own installation,
    // which is the other half of the same network. When this device is on an
    // encrypted face, that network's own open faces are left out altogether:
    // they are its open half, not a lookalike of the half this device joined.
    final openMix = radios.any((open) =>
        isOpen(open.tier) &&
        !isOwnOpenFace(open.bssid) &&
        radios.any((other) =>
            isEncrypted(other.tier) &&
            !(other.face && sameInstallation(other.bssid, open.bssid))));

    // The same rule with mutual announcements counted as one network. Where
    // only this version is satisfied, the pair differs in manufacturer alone.
    final openMixUnannounced = openMix &&
        radios.any((open) =>
            isOpen(open.tier) &&
            !(onFace &&
                ownBssid != null &&
                sameOrAnnounced(open.bssid, ownBssid)) &&
            radios.any((other) =>
                isEncrypted(other.tier) &&
                !(other.face && sameOrAnnounced(other.bssid, open.bssid))));
    final announcedOnly = openMix && !openMixUnannounced;

    // PMF is compared only between radios where it means something and is
    // optional: open radios have none to downgrade, and the standard requires
    // it on 6 GHz and for Enhanced Open, so beside a WPA2 radio those look
    // like a downgrade without being one.
    final pmfStates = twins
        .where((ap) {
          final t = parseOf(ap).tier;
          return WifiCapabilityParser.bandOf(ap.frequency) != '6 GHz' &&
              t != WifiSecurityTier.owe &&
              t != WifiSecurityTier.unknown &&
              !isOpen(t);
        })
        .map((ap) => parseOf(ap).pmf)
        .toSet();
    final pmfDowngrade = pmfStates.contains(PmfState.requiredByAp) &&
        pmfStates.contains(PmfState.absent);

    final ouis = radios
        .where((r) => !isLocallyAdministered(r.bssid))
        .map((r) => ouiOf(r.bssid))
        .toSet();
    final ownTypeKnown = info.securityTier != WifiSecurityTier.unknown;
    final ownType = info.securityType;
    final missingConnected = !missing
        ? ''
        : !ownTypeKnown
            ? ' This connection\'s access point ($bssid) is missing from the '
                'scan, so it could not be compared.'
            : ' This connection\'s access point ($bssid) is missing from the '
                'scan. The security type the phone reports for it'
                '${ownType == null ? '' : ', $ownType,'} stands in for it.';
    // Every radio that was counted, so the number and the list agree.
    final listing = [
      describe(twins),
      if (missing)
        '$bssid ${ownType ?? (ownTypeKnown ? 'Type not named' : 'Unknown')}, '
            'missing from the scan',
    ].join('; ');
    final howMany = bssids.length == 1
        ? '1 access point'
        : '${bssids.length} access points';

    final reasons = <String>[
      if (openMixUnannounced)
        'one of them is open while another is encrypted'
      else if (announcedOnly)
        'its open and its encrypted access point announce each other as the '
            'two halves of one Enhanced Open network, but come from different '
            'manufacturers. A venue that mixes router brands looks like this, '
            'and so does a lookalike that forges the announcement'
      if (pmfDowngrade)
        'one requires management-frame protection while another does not offer '
            'it at all, which is how a deauthentication attack is set up — or '
            'a WPA3-only radio beside a WPA2-only one',
    ];

    if (reasons.isNotEmpty) {
      return SecurityCheckModel.failed(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        severity: openMixUnannounced
            ? FindingSeverity.critical
            : FindingSeverity.warning,
        detail: '"$ssid" is advertised by $howMany: $listing. Flagged '
            'because ${reasons.join('; and ')}.$missingConnected',
      );
    }

    // Nothing wrong among the other radios says nothing about the one this
    // device is joined to when neither its scan entry nor its security type
    // could be read.
    if (missing && !ownTypeKnown) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        cause: UnavailableCause.platform,
        detail: 'This connection\'s access point ($bssid) was not in the scan '
            'list, and its security type could not be read, so it could not '
            'be compared with '
            '${twins.length == 1 ? 'the access point' : 'the ${twins.length} access points'} '
            'advertising "$ssid": ${describe(twins)}.',
      );
    }

    // A comparison needs two sides. With fewer than two readable radios,
    // "not a duplicate" would be a claim about something never compared.
    final readable = radios
        .where((r) => r.tier != WifiSecurityTier.unknown)
        .map((r) => r.bssid)
        .toSet();
    if (bssids.length > 1 && readable.length < 2) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        cause: UnavailableCause.platform,
        detail: '"$ssid" is advertised by $howMany, but this device could read '
            'the security settings of '
            '${readable.isEmpty ? 'none' : 'only one'} of them, so they could '
            'not be compared: $listing.',
      );
    }

    final unreadable = {
      for (final ap in twins)
        if (parseOf(ap).tier == WifiSecurityTier.unknown) ap.bssid,
    };
    final unreadableNote = unreadable.isEmpty
        ? ''
        : ' This device could not read the security settings of '
            '${unreadable.join(', ')}.';

    final openFaces =
        radios.where((r) => isOpen(r.tier) && paired(r.bssid)).length;
    if (openFaces > 0) {
      final encryptedFaces = radios.where((r) => r.face).length;
      final faceOn6GHz =
          twins.any((ap) => isOweFace(ap) && on6GHz(ap.frequency)) ||
              (ownFace && on6GHz(info.frequencyMhz));
      // Without the transition element there is no second, encrypted half on
      // the open radios' own bands: whoever joins those is unencrypted.
      final transition = twins.any((ap) => parseOf(ap).oweTransitionMode);
      return SecurityCheckModel(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        status: SecurityCheckStatus.passed,
        detail: transition
            ? '"$ssid" is an Enhanced Open transition network: $listing. Its '
                'open access ${openFaces == 1 ? 'point lets' : 'points let'} '
                'devices without Enhanced Open join unencrypted, while its '
                'encrypted ${encryptedFaces == 1 ? 'one serves' : 'ones serve'} '
                'devices that support it.'
                '${faceOn6GHz ? ' 6 GHz does not allow open networks, so there '
                    'it runs Enhanced Open only.' : ''}'
                '$unreadableNote That is one network with two faces, not a '
                'duplicate.$missingConnected'
            : '"$ssid" is open on some bands and runs Enhanced Open on 6 GHz, '
                'where open networks are not allowed: $listing. Only the 6 GHz '
                'radio encrypts traffic.$unreadableNote That is one network, '
                'not a duplicate.$missingConnected',
      );
    }

    // Built from the tiers actually read: "encryption on every one" only
    // when every radio was read and none is open, the open face of a
    // transition network included.
    final String settings;
    if (unreadable.isEmpty && tiers.length == 1) {
      settings = 'the same security settings';
    } else if (unreadable.isEmpty && !tiers.any(isOpen)) {
      settings = 'encryption on every one of them';
    } else {
      settings = 'different security settings';
    }

    if (ouis.length > 1) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        status: SecurityCheckStatus.passed,
        detail: '"$ssid" is advertised by $howMany with $settings but more '
            'than one manufacturer prefix (${ouis.join(', ')}): '
            '$listing.$unreadableNote That is usually a router plus an extender or mesh node of another brand. '
            'If nobody added a second device here, a lookalike that knows the '
            'password would look the same.$missingConnected',
      );
    }

    if (bssids.length > 1) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.evilTwin,
        name: name,
        status: SecurityCheckStatus.passed,
        detail: '"$ssid" is advertised by $howMany with $settings'
            '${ouis.length == 1 ? ' and one manufacturer prefix (${ouis.first})' : ''}: '
            '$listing.$unreadableNote That is one dual-band or mesh router, '
            'not a duplicate network.$missingConnected',
      );
    }

    // One radio and no missing one: a connection the scan missed is itself a
    // second radio, so it never ends up here.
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

  /// True when the locally-administered bit (0x02 of the first octet) is set:
  /// the address was assigned by the device, not burned in by a manufacturer.
  static bool isLocallyAdministered(String bssid) {
    if (bssid.length < 2) return false;
    final first = int.tryParse(bssid.substring(0, 2), radix: 16);
    return first != null && (first & 0x02) != 0;
  }

  /// The manufacturer prefix (OUI): the first three octets, with the
  /// locally-administered bit (0x02 of the first octet) cleared. Routers
  /// derive their guest and extra-band BSSIDs by setting that bit on their own
  /// address, so `a6:2b:b0` and `a4:2b:b0` are the same manufacturer.
  static String ouiOf(String bssid) {
    if (bssid.length < 8) return bssid;
    final prefix = bssid.substring(0, 8).toLowerCase();
    final first = int.tryParse(prefix.substring(0, 2), radix: 16);
    if (first == null) return prefix;
    final universal = (first & ~0x02).toRadixString(16).padLeft(2, '0');
    return '$universal${prefix.substring(2)}';
  }

  /// Whether two BSSIDs plausibly come from one router or one vendor's
  /// system: the same manufacturer prefix, or, when either address is locally
  /// administered, the same last five octets. OpenWrt derives its extra
  /// interfaces' addresses by changing several bits of the first octet only,
  /// so `a6:2b:b0:12:34:56` and `a2:2b:b0:12:34:56` are one router although
  /// [ouiOf] tells them apart.
  ///
  /// This keeps ordinary layouts from being flagged. It is not a security
  /// boundary: anyone can broadcast any BSSID.
  static bool sameInstallation(String a, String b) {
    if (ouiOf(a) == ouiOf(b)) return true;
    if (!isLocallyAdministered(a) && !isLocallyAdministered(b)) return false;
    return a.length == 17 &&
        b.length == 17 &&
        a.substring(3).toLowerCase() == b.substring(3).toLowerCase();
  }

  // ---------------------------------------------------------------------
  // Second sources folded into the probes
  // ---------------------------------------------------------------------

  /// Adds Android's own captive-portal and validation flags to the probe.
  ///
  /// The probe keeps its verdict when it ran. When it could not tell,
  /// Android's NET_CAPABILITY_CAPTIVE_PORTAL is real evidence of a portal and
  /// turns the unknown into a finding.
  ///
  /// When the probe did not travel over the Wi-Fi, Android's own check is the
  /// only one that did: its flags belong to the Wi-Fi network, whatever the
  /// default route is. So NET_CAPABILITY_VALIDATED counts as a pass there,
  /// and only there. On the Wi-Fi's own path, a network that blocks this
  /// probe while Android got through is not evidence that nothing is in the
  /// way.
  static SecurityCheckModel refinePortalWithOs(
      SecurityCheckModel probe, ConnectionSnapshot c) {
    if (probe.unavailable && c.captivePortal == true) {
      return SecurityCheckModel.failed(
        kind: SecurityCheckKind.captivePortal,
        name: probe.name,
        severity: FindingSeverity.warning,
        detail: 'Android reports a captive portal on this network '
            '(NET_CAPABILITY_CAPTIVE_PORTAL). ${probe.detail}',
      );
    }

    if (probe.unavailable &&
        probe.cause == UnavailableCause.notOverWifi &&
        c.validated == true) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.captivePortal,
        name: probe.name,
        status: SecurityCheckStatus.passed,
        detail: 'Android\'s own connectivity check over this Wi-Fi got through '
            '(NET_CAPABILITY_VALIDATED), so no sign-in page was in the way '
            'when Android last checked. ${probe.detail}',
      );
    }

    final notes = <String>[
      if (c.captivePortal == true && probe.passed)
        'Android still flags a captive portal on this network, so its flag '
            'may be stale.',
      if (c.validated == false && !probe.failed)
        'Android has not validated internet access on this network.',
      if (c.validated == true && c.captivePortal != true && probe.passed)
        'Android also validated internet access on this network.',
    ];
    if (notes.isEmpty) return probe;
    return SecurityCheckModel.withDetail(
        probe, '${probe.detail} ${notes.join(' ')}');
  }

  /// Says whether Private DNS carried the lookups the DNS probe made.
  ///
  /// In strict mode, where the user named a provider, Android sends every
  /// lookup to that provider, so this network's DNS server was never asked
  /// and the probe's answer says nothing about it. In automatic mode the
  /// lookups still go to this network's own server, only encrypted.
  static SecurityCheckModel annotateDnsWithPrivateDns(
      SecurityCheckModel dns, ConnectionSnapshot c) {
    if (c.privateDnsActive != true) return dns;
    final named = c.privateDnsServer?.trim();
    final server = named == null || named.isEmpty ? null : named;
    if (server != null && dns.isVerdict) {
      return SecurityCheckModel.unavailable(
        kind: dns.kind,
        name: dns.name,
        cause: UnavailableCause.device,
        detail: 'Private DNS sends this phone\'s lookups, encrypted, to '
            '$server, so this network\'s own DNS server was not used and could '
            'not be tested. (Through $server the probe found: ${dns.detail})',
      );
    }
    final note = server == null
        ? 'Private DNS is on in automatic mode: lookups are encrypted on '
            'their way to this network\'s resolver, which still answers them.'
        : 'Private DNS to $server is on: lookups are encrypted and bypass '
            'this network\'s resolver entirely.';
    return SecurityCheckModel.withDetail(dns, '${dns.detail} $note');
  }

  /// Turns a certificate failure into "check your clock" when the device
  /// clock is far from the network's time, because then every certificate
  /// fails validation whatever the network does, and the finding would send
  /// the user after an attacker who is not there.
  ///
  /// [serverDate] is the `Date` of a genuine 204 from Google's connectivity
  /// check (plus its `Age`), and null otherwise — always on iOS, and whenever
  /// a portal answered instead. It travels over plain HTTP, so a network that
  /// intercepts traffic can fake it. Two limits keep that harmless:
  /// - only a critical failure, where no site verified, is converted: when
  ///   any site verified, the clock is evidently right, because validation
  ///   itself checks the dates against it;
  /// - the result is "unconfirmed", never "secure", and its wording names
  ///   both explanations, so a user whose clock was already right knows to
  ///   distrust the network.
  /// The TLS probe applies the same reasoning to the certificate dates it
  /// was shown, which it reports itself.
  static SecurityCheckModel adjustTlsForClockSkew(
    SecurityCheckModel tls, {
    required DateTime? serverDate,
    required DateTime deviceNow,
  }) {
    if (!tls.failed ||
        tls.severity != FindingSeverity.critical ||
        serverDate == null) {
      return tls;
    }
    final skew = deviceNow.difference(serverDate);
    if (skew.abs() < _kClockSkewLimit) return tls;

    final days = (skew.inMinutes.abs() / Duration.minutesPerDay).round();
    final amount = days >= 1 ? '$days day${days == 1 ? '' : 's'}' : 'a day';
    return SecurityCheckModel.unavailable(
      kind: SecurityCheckKind.tls,
      name: tls.name,
      cause: UnavailableCause.device,
      detail: 'This device\'s clock is about $amount '
          '${skew.isNegative ? 'behind' : 'ahead of'} the time this network '
          'reports: ${tls.detail} Either the clock is wrong, and then no '
          'certificate can be checked here, or this network is faking both '
          'the time and the certificates. Set the date and time to automatic, '
          'then scan again; if they were already right, do not trust this '
          'network.',
    );
  }

  /// Combines the interface-list heuristic with the operating system's own
  /// VPN report. When the operating system says, it decides: it knows which
  /// network carries this app's traffic, while a tunnel-named interface can
  /// belong to Wi-Fi calling (IWLAN runs over IPsec) or to a service that
  /// carries none of it, and a false "VPN on" would tell the user their
  /// traffic is protected when it is not. The heuristic stands alone only
  /// when the operating system could not be asked.
  static SecurityCheckModel mergeVpnEvidence(
      SecurityCheckModel tunnel, ConnectionSnapshot c) {
    final os = c.vpnActive;
    if (os == null) return tunnel;

    final evidence = c.vpnEvidence;
    if (os) {
      return SecurityCheckModel.informational(
        kind: SecurityCheckKind.vpn,
        name: tunnel.name,
        present: true,
        // The heuristic's own conclusion ("not going through a VPN") would
        // contradict the operating system, which decides; only the fact that
        // no tunnel-named interface was seen is worth keeping.
        detail: tunnel.present == true
            ? '${tunnel.detail} ${evidence ?? 'The operating system also '
                'reports an active VPN.'}'
            : '${evidence ?? 'The operating system reports an active VPN.'} '
                'No tunnel-named interface appeared in the interface list, '
                'which is normal for VPNs that name theirs differently.',
      );
    }

    if (tunnel.present == true) {
      return SecurityCheckModel.informational(
        kind: SecurityCheckKind.vpn,
        name: tunnel.name,
        present: false,
        detail: '${evidence ?? 'The operating system reports no VPN on the '
            'active network.'} A tunnel interface exists (${tunnel.detail}) '
            'but does not carry this app\'s traffic — Wi-Fi calling and some '
            'system services use one.',
      );
    }

    return SecurityCheckModel.informational(
      kind: SecurityCheckKind.vpn,
      name: tunnel.name,
      present: false,
      detail: '${tunnel.detail} ${evidence ?? 'The operating system reports '
          'no VPN on the active network.'}',
    );
  }

  /// Reports a proxy configured for this network, read from the operating
  /// system. Informational: the verdict cautions on it.
  static SecurityCheckModel checkProxy(ConnectionSnapshot c) {
    const name = 'Proxy';
    if (!c.proxyKnown) {
      return SecurityCheckModel.informational(
        kind: SecurityCheckKind.proxy,
        name: name,
        present: null,
        detail: 'The proxy configuration could not be read on this device'
            '${c.unavailableReason == null ? '' : ' (${c.unavailableReason})'}.',
      );
    }
    // iOS reports the proxy of the connection it uses for internet. When
    // that is a VPN or mobile data, the reading says nothing about the Wi-Fi.
    if (c.isIos && c.defaultRoute != 'wifi') {
      final using = switch (c.defaultRoute) {
        null => 'and which connection that is could not be read',
        'vpn' => 'which right now is your VPN, not this Wi-Fi',
        'cellular' => 'which right now is mobile data, not this Wi-Fi',
        'ethernet' => 'which right now is a wired connection, not this Wi-Fi',
        _ => 'which right now is another connection, not this Wi-Fi',
      };
      return SecurityCheckModel.informational(
        kind: SecurityCheckKind.proxy,
        name: name,
        present: null,
        detail: 'iPhone reports the proxy of the connection it is using for '
            'internet, $using, so this Wi-Fi\'s proxy setting could not be '
            'read.',
      );
    }
    if (c.pacUrl != null) {
      return SecurityCheckModel.informational(
        kind: SecurityCheckKind.proxy,
        name: name,
        present: true,
        detail: 'A proxy auto-config file is set for this network '
            '(${c.pacUrl}). Whoever controls that file decides where web traffic '
            'goes${c.httpProxy == null ? '' : ', and ${c.httpProxy} is set as '
                'the proxy'}.',
      );
    }
    if (c.httpProxy != null) {
      return SecurityCheckModel.informational(
        kind: SecurityCheckKind.proxy,
        name: name,
        present: true,
        detail: 'Web traffic on this network is sent through the proxy '
            '${c.httpProxy}. Whoever runs it sees which sites you visit and '
            'any traffic that is not encrypted end to end.',
      );
    }
    return const SecurityCheckModel.informational(
      kind: SecurityCheckKind.proxy,
      name: name,
      present: false,
      detail: 'No HTTP proxy or proxy auto-config is set for this network.',
    );
  }
}
