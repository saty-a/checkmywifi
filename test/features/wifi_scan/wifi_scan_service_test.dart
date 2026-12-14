import 'package:checkmywifi/features/wifi_scan/data/datasources/access_point_scanner.dart';
import 'package:checkmywifi/features/wifi_scan/data/datasources/connection_reader.dart';
import 'package:checkmywifi/features/wifi_scan/data/datasources/wifi_scan_service.dart';
import 'package:checkmywifi/features/wifi_scan/data/models/connection_snapshot.dart';
import 'package:checkmywifi/features/wifi_scan/data/models/security_check_model.dart';
import 'package:checkmywifi/features/wifi_scan/data/models/wifi_info_model.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_permission.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_check.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/domain/repositories/scan_permission_gate.dart';
import 'package:checkmywifi/features/wifi_scan/domain/security_resolver.dart';
import 'package:checkmywifi/features/wifi_scan/domain/usecases/calculate_security_score_usecase.dart';
import 'package:checkmywifi/features/wifi_scan/domain/wifi_capability_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// Counts calls so a test can prove the service never asked for permission.
class _CountingGate implements ScanPermissionGate {
  int reads = 0;
  int requests = 0;

  @override
  Future<ScanPermission> read() async {
    reads++;
    return const ScanPermission.granted();
  }

  @override
  Future<ScanPermission> request() async {
    requests++;
    return const ScanPermission.granted();
  }
}

// Capability strings as Android prints them.
const _wpa2 = '[WPA2-PSK-CCMP][RSN-PSK-CCMP][ESS]';
const _wpa2PmfRequired = '[RSN-PSK-CCMP][ESS][MFPR][MFPC]';
const _wpa3 = '[RSN-SAE-CCMP][ESS][MFPR][MFPC]';
const _open = '[ESS]';
const _owe = '[RSN-OWE-CCMP][ESS][MFPR][MFPC]';

/// The open half of an Enhanced Open transition pair.
const _oweTransitionOpen = '[RSN-OWE_TRANSITION-CCMP][ESS]';

/// The OWE half of a transition pair: its own OWE group plus the transition
/// element pointing back at the open half.
const _oweTransitionOwe =
    '[RSN-OWE-CCMP][RSN-OWE_TRANSITION-CCMP][ESS][MFPR][MFPC]';

ApSnapshot _ap(
  String bssid, {
  String ssid = 'Home',
  String caps = _wpa2,
  int frequency = 2437,
  int level = -50,
}) =>
    ApSnapshot(
      ssid: ssid,
      bssid: bssid,
      capabilities: caps,
      level: level,
      frequency: frequency,
    );

ApScanResult _scan(List<ApSnapshot> aps) =>
    ApScanResult(status: ApScanStatus.ok, accessPoints: aps);

WifiInfoModel _on(String? ssid, {String? bssid}) =>
    WifiInfoModel(ssid: ssid, bssid: bssid);

const _portalPassed = SecurityCheckModel(
  kind: SecurityCheckKind.captivePortal,
  name: 'Captive Portal',
  status: SecurityCheckStatus.passed,
  detail: 'HTTP 204 from the probe.',
);

const _portalBlocked = SecurityCheckModel.unavailable(
  kind: SecurityCheckKind.captivePortal,
  name: 'Captive Portal',
  cause: UnavailableCause.network,
  detail: 'The probe timed out.',
);

const _portalFailed = SecurityCheckModel.failed(
  kind: SecurityCheckKind.captivePortal,
  name: 'Captive Portal',
  severity: FindingSeverity.warning,
  detail: 'Redirected to a sign-in page.',
);

const _dnsPassed = SecurityCheckModel(
  kind: SecurityCheckKind.dns,
  name: 'DNS Integrity',
  status: SecurityCheckStatus.passed,
  detail: 'Resolver answers match DNS-over-HTTPS.',
);

const _dnsFailed = SecurityCheckModel.failed(
  kind: SecurityCheckKind.dns,
  name: 'DNS Integrity',
  severity: FindingSeverity.critical,
  detail: 'Resolver redirected one.one.one.one.',
);

const _tlsFailed = SecurityCheckModel.failed(
  kind: SecurityCheckKind.tls,
  name: 'TLS Certificate',
  severity: FindingSeverity.critical,
  detail: 'Certificate for example.com was rejected.',
);

const _tlsPassed = SecurityCheckModel(
  kind: SecurityCheckKind.tls,
  name: 'TLS Certificate',
  status: SecurityCheckStatus.passed,
  detail: 'Certificates verified.',
);

const _tlsBlocked = SecurityCheckModel.unavailable(
  kind: SecurityCheckKind.tls,
  name: 'TLS Certificate',
  cause: UnavailableCause.network,
  detail: 'Handshake reset.',
);

// Worded exactly as NetworkProbeService.checkVpnTunnel words them.
const _tunnelOn = SecurityCheckModel.informational(
  kind: SecurityCheckKind.vpn,
  name: 'VPN Tunnel',
  present: true,
  detail: 'VPN active on tun0 (10.8.0.2).',
);

const _tunnelOff = SecurityCheckModel.informational(
  kind: SecurityCheckKind.vpn,
  name: 'VPN Tunnel',
  present: false,
  detail: 'No tunnel interface present among 4 interfaces — traffic is not '
      'going through a VPN.',
);

const _tunnelUnknown = SecurityCheckModel.informational(
  kind: SecurityCheckKind.vpn,
  name: 'VPN Tunnel',
  present: null,
  detail: 'Could not read the interface list — VPN state unknown.',
);

/// The model the service builds, from what the platform negotiated and what
/// the matched access point advertises.
WifiInfoModel _resolved({NegotiatedSecurity? negotiated, ApSnapshot? matched}) =>
    WifiInfoModel.from(
      ssid: 'Home',
      bssid: matched?.bssid,
      ipAddress: null,
      gatewayIp: null,
      subnetMask: null,
      matchedAp: matched,
      security: SecurityResolver.resolve(
        negotiated: negotiated,
        advertised: matched == null
            ? null
            : WifiCapabilityParser.parse(matched.capabilities),
      ),
      securityUnavailableReason: 'Nothing reported the security type.',
    );

void main() {
  group('cleanSsid', () {
    for (final (raw, expected) in <(String?, String?)>[
      (null, null),
      ('', null),
      ('   ', null),
      ('Home', 'Home'),
      ('"Home"', 'Home'),
      ('  "Home"  ', 'Home'),
      ('" Home "', 'Home'),
      ('""', null),
      ('" "', null),
      ('<unknown ssid>', null),
      ('"<unknown ssid>"', null),
      ('My "Quoted" Net', 'My "Quoted" Net'),
      ('"Cafe', '"Cafe'),
    ]) {
      test('[$raw] -> $expected', () {
        expect(WifiScanService.cleanSsid(raw), expected);
      });
    }
  });

  group('validRssi', () {
    for (final (rssi, expected) in <(int?, int?)>[
      (null, null),
      (-127, null), // WifiInfo.INVALID_RSSI
      (-128, null),
      (-126, -126),
      (-54, -54),
      (-1, -1),
      (0, null),
      (12, null),
    ]) {
      test('$rssi -> $expected', () {
        expect(WifiScanService.validRssi(rssi), expected);
      });
    }
  });

  group('validFrequency', () {
    for (final (mhz, expected) in <(int?, int?)>[
      (null, null),
      (-1, null), // Android's "unknown"
      (0, null),
      (2412, 2412),
      (5180, 5180),
      (5975, 5975),
    ]) {
      test('$mhz -> $expected', () {
        expect(WifiScanService.validFrequency(mhz), expected);
      });
    }
  });

  group('standardLabelOf', () {
    for (final (code, phrase) in <(int?, String?)>[
      (null, null),
      (0, null), // WIFI_STANDARD_UNKNOWN
      (1, '802.11a/b/g'),
      (2, null),
      (3, null),
      (4, '802.11n'),
      (5, '802.11ac'),
      (6, '802.11ax'),
      (7, '802.11ad'),
      (8, '802.11be'),
      (9, null),
    ]) {
      test('$code -> $phrase', () {
        final label = WifiScanService.standardLabelOf(code);
        if (phrase == null) {
          expect(label, isNull);
        } else {
          expect(label, contains(phrase));
        }
      });
    }
  });

  group('ouiOf', () {
    for (final (bssid, expected) in <(String, String)>[
      ('a4:2b:b0:11:22:33', 'a4:2b:b0'),
      // The locally-administered bit is cleared: same manufacturer.
      ('a6:2b:b0:11:22:33', 'a4:2b:b0'),
      ('A6:2B:B0:11:22:33', 'a4:2b:b0'),
      ('3e:84:6a:00:00:01', '3c:84:6a'),
      ('3c:84:6a:00:00:01', '3c:84:6a'),
      ('02:00:00:00:00:00', '00:00:00'),
      ('a4:2b', 'a4:2b'),
      ('zz:2b:b0:11:22:33', 'zz:2b:b0'),
    ]) {
      test('$bssid -> $expected', () {
        expect(WifiScanService.ouiOf(bssid), expected);
      });
    }
  });

  group('isLocallyAdministered', () {
    for (final (bssid, expected) in <(String, bool)>[
      ('a6:2b:b0:11:22:33', true),
      ('A6:2B:B0:11:22:33', true),
      ('a4:2b:b0:11:22:33', false),
      ('02:00:00:00:00:00', true),
      ('00:11:22:33:44:55', false),
      ('f2:11:22:33:44:55', true),
      ('3e', true),
      ('a', false),
      ('', false),
      ('zz:11:22:33:44:55', false),
    ]) {
      test('[$bssid] -> $expected', () {
        expect(WifiScanService.isLocallyAdministered(bssid), expected);
      });
    }
  });

  group('negotiatedSecurityOf', () {
    for (final (label, connection, expected)
        in <(String, ConnectionSnapshot, NegotiatedSecurity?)>[
      (
        'Android PSK',
        const ConnectionSnapshot(platform: 'android', securityTypeCode: 2),
        NegotiatedSecurity.psk,
      ),
      (
        'Android SAE',
        const ConnectionSnapshot(platform: 'android', securityTypeCode: 4),
        NegotiatedSecurity.sae,
      ),
      (
        'Android UNKNOWN (-1)',
        const ConnectionSnapshot(platform: 'android', securityTypeCode: -1),
        NegotiatedSecurity.unknown,
      ),
      (
        'Android without a code',
        const ConnectionSnapshot(platform: 'android'),
        null,
      ),
      (
        'iOS personal (2 means something else on iOS)',
        const ConnectionSnapshot(platform: 'ios', securityTypeCode: 2),
        NegotiatedSecurity.personal,
      ),
      (
        'iOS unknown (4)',
        const ConnectionSnapshot(platform: 'ios', securityTypeCode: 4),
        NegotiatedSecurity.unknown,
      ),
      (
        'iOS without a code',
        const ConnectionSnapshot(platform: 'ios'),
        null,
      ),
      (
        'a code from no known platform',
        const ConnectionSnapshot(platform: null, securityTypeCode: 2),
        null,
      ),
      (
        'nothing read at all',
        const ConnectionSnapshot.unavailable('no reader'),
        null,
      ),
    ]) {
      test(label, () {
        expect(WifiScanService.negotiatedSecurityOf(connection), expected);
      });
    }
  });

  group('whySecurityUnknown', () {
    group('on iOS', () {
      const iosScan = ApScanResult(
        status: ApScanStatus.unsupportedPlatform,
        reason: 'Apple does not permit access-point scanning on iOS.',
      );

      for (final (label, connection, cause, phrase)
          in <(String, ConnectionSnapshot, UnavailableCause, String)>[
        (
          'location denied',
          const ConnectionSnapshot(
              platform: 'ios', onWifi: true, locationAuthorization: 'denied'),
          UnavailableCause.permission,
          'Location access is off',
        ),
        (
          'location restricted',
          const ConnectionSnapshot(
              platform: 'ios',
              onWifi: true,
              locationAuthorization: 'restricted'),
          UnavailableCause.permission,
          'Location access is off',
        ),
        (
          'location not asked yet',
          const ConnectionSnapshot(
              platform: 'ios',
              onWifi: true,
              locationAuthorization: 'notDetermined'),
          UnavailableCause.permission,
          'not been granted',
        ),
        (
          'Precise Location off',
          const ConnectionSnapshot(
            platform: 'ios',
            onWifi: true,
            locationAuthorization: 'authorizedWhenInUse',
            preciseLocation: false,
          ),
          UnavailableCause.permission,
          'Precise Location',
        ),
        (
          'a denial outranks Precise Location',
          const ConnectionSnapshot(
            platform: 'ios',
            onWifi: true,
            locationAuthorization: 'denied',
            preciseLocation: false,
          ),
          UnavailableCause.permission,
          'Location access is off',
        ),
        (
          'fetchCurrent empty while on Wi-Fi',
          const ConnectionSnapshot(
            platform: 'ios',
            onWifi: true,
            locationAuthorization: 'authorizedWhenInUse',
            preciseLocation: true,
            hotspotFetched: false,
          ),
          UnavailableCause.platform,
          'entitlement',
        ),
        (
          'fetchCurrent empty and not on Wi-Fi',
          const ConnectionSnapshot(
            platform: 'ios',
            onWifi: false,
            locationAuthorization: 'authorizedWhenInUse',
            preciseLocation: true,
            hotspotFetched: false,
          ),
          UnavailableCause.platform,
          'no connected Wi-Fi',
        ),
        (
          'security type code 4',
          const ConnectionSnapshot(
            platform: 'ios',
            onWifi: true,
            locationAuthorization: 'authorizedWhenInUse',
            preciseLocation: true,
            hotspotFetched: true,
            securityTypeCode: 4,
          ),
          UnavailableCause.platform,
          'as unknown',
        ),
        (
          'no security type reported at all',
          const ConnectionSnapshot(
            platform: 'ios',
            onWifi: true,
            locationAuthorization: 'authorizedWhenInUse',
            preciseLocation: true,
            hotspotFetched: true,
          ),
          UnavailableCause.platform,
          'did not report',
        ),
      ]) {
        test(label, () {
          final why = WifiScanService.whySecurityUnknown(
            scan: iosScan,
            connection: connection,
            bssid: null,
            advertised: null,
          );
          expect(why.cause, cause);
          expect(why.reason, contains(phrase));
          // The Android wording must never reach an iPhone.
          expect(why.reason, isNot(contains('Android')));
        });
      }

      test('Location Services off outranks what iOS says about the app', () {
        // With the device-wide switch off, iOS reports "denied" for every
        // app, and the app's own setting is the wrong place to send the user.
        for (final status in <String?>[
          'denied',
          'notDetermined',
          'authorizedWhenInUse',
          null,
        ]) {
          final why = WifiScanService.whySecurityUnknown(
            scan: iosScan,
            connection: ConnectionSnapshot(
                platform: 'ios', onWifi: true, locationAuthorization: status),
            bssid: null,
            advertised: null,
            locationServiceOff: true,
          );
          expect(why.cause, UnavailableCause.permission, reason: '$status');
          expect(why.reason, contains('Location Services is switched off'));
        }
      });
    });

    group('on Android', () {
      const oldAndroid = ConnectionSnapshot(platform: 'android', sdkInt: 30);
      final threeAps = _scan(<ApSnapshot>[
        _ap('a4:2b:b0:00:00:01'),
        _ap('a4:2b:b0:00:00:02', ssid: 'Neighbour'),
        _ap('3c:84:6a:00:00:01', ssid: 'Other'),
      ]);

      for (final (label, scan, bssid, cause, phrase)
          in <(String, ApScanResult, String?, UnavailableCause, String)>[
        (
          'scanning unsupported, no reason given',
          const ApScanResult(status: ApScanStatus.unsupportedPlatform),
          null,
          UnavailableCause.platform,
          'not supported',
        ),
        (
          'scanning unsupported keeps its reason',
          const ApScanResult(
              status: ApScanStatus.unsupportedPlatform,
              reason: 'No Wi-Fi hardware.'),
          null,
          UnavailableCause.platform,
          'No Wi-Fi hardware.',
        ),
        (
          'permission denied keeps the scan reason',
          const ApScanResult(
              status: ApScanStatus.permissionDenied,
              reason: 'Location permission denied.'),
          null,
          UnavailableCause.permission,
          'Location permission denied.',
        ),
        (
          'location service off',
          const ApScanResult(
              status: ApScanStatus.locationServiceDisabled,
              reason: 'Location is switched off.'),
          null,
          UnavailableCause.permission,
          'Location is switched off.',
        ),
        (
          'scan failed, no reason given',
          const ApScanResult(status: ApScanStatus.unavailable),
          null,
          UnavailableCause.platform,
          'could not be read',
        ),
        (
          'scan ran but the BSSID was not disclosed',
          threeAps,
          null,
          UnavailableCause.platform,
          'BSSID',
        ),
        (
          'scan ran but no entry has the BSSID',
          threeAps,
          'a4:2b:b0:00:00:09',
          UnavailableCause.platform,
          'a4:2b:b0:00:00:09',
        ),
      ]) {
        test(label, () {
          final why = WifiScanService.whySecurityUnknown(
            scan: scan,
            connection: oldAndroid,
            bssid: bssid,
            advertised: null,
          );
          expect(why.cause, cause);
          expect(why.reason, contains(phrase));
        });
      }

      test('a scan that ran says how many access points it saw', () {
        final why = WifiScanService.whySecurityUnknown(
          scan: threeAps,
          connection: oldAndroid,
          bssid: 'a4:2b:b0:00:00:09',
          advertised: null,
        );
        expect(why.reason, contains('3 scanned'));
      });

      test('capabilities nobody could interpret are quoted verbatim', () {
        final advertised = WifiCapabilityParser.parse('[RSN-?-CCMP][ESS]');
        expect(advertised.tier, WifiSecurityTier.unknown);

        final why = WifiScanService.whySecurityUnknown(
          scan: threeAps,
          connection: oldAndroid,
          bssid: 'a4:2b:b0:00:00:01',
          advertised: advertised,
        );
        expect(why.cause, UnavailableCause.platform);
        expect(why.reason, contains('[RSN-?-CCMP][ESS]'));
      });

      group('the Android 12+ note', () {
        for (final (label, connection, noted) in <(String, ConnectionSnapshot, bool)>[
          (
            'added when Android 12 answered UNKNOWN',
            const ConnectionSnapshot(
                platform: 'android', sdkInt: 31, securityTypeCode: -1),
            true,
          ),
          (
            'added when Android 14 answered UNKNOWN',
            const ConnectionSnapshot(
                platform: 'android', sdkInt: 34, securityTypeCode: -1),
            true,
          ),
          (
            'left out below Android 12, which has no such API',
            const ConnectionSnapshot(platform: 'android', sdkInt: 30),
            false,
          ),
          (
            'left out when the SDK level is unknown',
            const ConnectionSnapshot(platform: 'android'),
            false,
          ),
        ]) {
          test(label, () {
            final why = WifiScanService.whySecurityUnknown(
              scan: threeAps,
              connection: connection,
              bssid: null,
              advertised: null,
            );
            expect(why.reason.contains('Android also reported'), noted);
          });
        }

        test(
          'left out when Android 12+ sent no security type at all',
          () {
            final why = WifiScanService.whySecurityUnknown(
              scan: threeAps,
              connection:
                  const ConnectionSnapshot(platform: 'android', sdkInt: 33),
              bssid: null,
              advertised: null,
            );
            // Nothing was reported, so "Android also reported ... unknown"
            // would describe a measurement that was never taken.
            expect(why.reason, isNot(contains('Android also reported')));
          },
        );
      });
    });
  });

  group('refinePortalWithOs', () {
    test('a blocked probe plus Android\'s portal flag becomes a warning', () {
      final refined = WifiScanService.refinePortalWithOs(
        _portalBlocked,
        const ConnectionSnapshot(platform: 'android', captivePortal: true),
      );
      expect(refined.status, SecurityCheckStatus.failed);
      expect(refined.severity, FindingSeverity.warning);
      expect(refined.kind, SecurityCheckKind.captivePortal);
      expect(refined.name, _portalBlocked.name);
      expect(refined.cause, isNull);
      expect(refined.detail, contains('NET_CAPABILITY_CAPTIVE_PORTAL'));
      expect(refined.detail, contains(_portalBlocked.detail));
    });

    test('a blocked probe without the flag stays unavailable', () {
      for (final flag in <bool?>[false, null]) {
        final refined = WifiScanService.refinePortalWithOs(
          _portalBlocked,
          ConnectionSnapshot(platform: 'android', captivePortal: flag),
        );
        expect(refined, equals(_portalBlocked), reason: 'captivePortal $flag');
      }
    });

    test('a blocked probe on an unvalidated network says so and stays blocked',
        () {
      final refined = WifiScanService.refinePortalWithOs(
        _portalBlocked,
        const ConnectionSnapshot(platform: 'android', validated: false),
      );
      expect(refined.status, SecurityCheckStatus.unavailable);
      expect(refined.cause, UnavailableCause.network);
      expect(refined.detail, startsWith(_portalBlocked.detail));
      expect(refined.detail, contains('not validated'));
    });

    test('a passing probe keeps its pass and notes a stale portal flag', () {
      final refined = WifiScanService.refinePortalWithOs(
        _portalPassed,
        const ConnectionSnapshot(platform: 'android', captivePortal: true),
      );
      expect(refined.status, SecurityCheckStatus.passed);
      expect(refined.detail, startsWith(_portalPassed.detail));
      expect(refined.detail, contains('stale'));
    });

    test('a passing probe on an unvalidated network says so', () {
      final refined = WifiScanService.refinePortalWithOs(
        _portalPassed,
        const ConnectionSnapshot(platform: 'android', validated: false),
      );
      expect(refined.status, SecurityCheckStatus.passed);
      expect(refined.detail, contains('not validated'));
    });

    test('a passing probe on a validated network says Android agrees', () {
      for (final flag in <bool?>[false, null]) {
        final refined = WifiScanService.refinePortalWithOs(
          _portalPassed,
          ConnectionSnapshot(
              platform: 'android', validated: true, captivePortal: flag),
        );
        expect(refined.status, SecurityCheckStatus.passed);
        expect(refined.detail, contains('also validated'),
            reason: 'captivePortal $flag');
      }
    });

    test('validated plus a portal flag notes the flag, not agreement', () {
      final refined = WifiScanService.refinePortalWithOs(
        _portalPassed,
        const ConnectionSnapshot(
            platform: 'android', validated: true, captivePortal: true),
      );
      expect(refined.detail, contains('stale'));
      expect(refined.detail, isNot(contains('also validated')));
    });

    test('a probe that found a portal is left as it is', () {
      for (final connection in <ConnectionSnapshot>[
        const ConnectionSnapshot(platform: 'android', validated: false),
        const ConnectionSnapshot(platform: 'android', captivePortal: true),
        const ConnectionSnapshot(platform: 'android', validated: true),
      ]) {
        expect(
          WifiScanService.refinePortalWithOs(_portalFailed, connection),
          equals(_portalFailed),
        );
      }
    });

    test('nothing from the OS changes nothing', () {
      const none = ConnectionSnapshot.unavailable('no reader');
      for (final probe in <SecurityCheckModel>[
        _portalPassed,
        _portalBlocked,
        _portalFailed,
      ]) {
        expect(WifiScanService.refinePortalWithOs(probe, none), equals(probe));
      }
    });

    test('a blocked probe stays blocked although Android got through', () {
      // Something stopped the probe on the Wi-Fi's own path. That Android's
      // check got through is not evidence that nothing is in the way.
      expect(
        WifiScanService.refinePortalWithOs(
          _portalBlocked,
          const ConnectionSnapshot(platform: 'android', validated: true),
        ),
        equals(_portalBlocked),
      );
    });

    group('when the probe did not travel over the Wi-Fi', () {
      for (final route in <String?>['vpn', 'cellular', 'ethernet', null]) {
        final moved = WifiScanService.offWifi(_portalPassed, route);

        test('over $route, Android validating the Wi-Fi is a pass', () {
          final refined = WifiScanService.refinePortalWithOs(
            moved,
            const ConnectionSnapshot(
                platform: 'android', validated: true, captivePortal: false),
          );
          expect(refined.status, SecurityCheckStatus.passed);
          expect(refined.kind, SecurityCheckKind.captivePortal);
          expect(refined.cause, isNull);
          expect(refined.detail, contains('NET_CAPABILITY_VALIDATED'));
          expect(refined.detail, contains(moved.detail));
        });

        test('over $route, the portal flag outranks validation', () {
          for (final validated in <bool?>[true, false, null]) {
            final refined = WifiScanService.refinePortalWithOs(
              moved,
              ConnectionSnapshot(
                  platform: 'android',
                  validated: validated,
                  captivePortal: true),
            );
            expect(refined.status, SecurityCheckStatus.failed,
                reason: 'validated $validated');
            expect(refined.severity, FindingSeverity.warning);
          }
        });

        test('over $route, neither flag leaves it unmeasured', () {
          final refined = WifiScanService.refinePortalWithOs(
            moved,
            const ConnectionSnapshot(
                platform: 'android', validated: false, captivePortal: false),
          );
          expect(refined.status, SecurityCheckStatus.unavailable);
          expect(refined.cause, UnavailableCause.notOverWifi);
          expect(refined.detail, contains('not validated'));
        });

        test('over $route, iOS reports no flag so it stays unmeasured', () {
          expect(
            WifiScanService.refinePortalWithOs(
                moved, const ConnectionSnapshot(platform: 'ios')),
            equals(moved),
          );
        });
      }
    });
  });

  group('annotateDnsWithPrivateDns', () {
    test('without Private DNS the check is unchanged', () {
      for (final active in <bool?>[false, null]) {
        expect(
          WifiScanService.annotateDnsWithPrivateDns(
            _dnsPassed,
            ConnectionSnapshot(
                platform: 'android',
                privateDnsActive: active,
                privateDnsServer: 'dns.example'),
          ),
          equals(_dnsPassed),
          reason: 'privateDnsActive $active',
        );
      }
    });

    for (final probe in <SecurityCheckModel>[_dnsPassed, _dnsFailed]) {
      test('strict mode: a ${probe.status.name} probe tested the named server, '
          'not the network', () {
        final noted = WifiScanService.annotateDnsWithPrivateDns(
          probe,
          const ConnectionSnapshot(
              platform: 'android',
              privateDnsActive: true,
              privateDnsServer: 'dns.example'),
        );
        expect(noted.status, SecurityCheckStatus.unavailable);
        expect(noted.cause, UnavailableCause.device);
        expect(noted.severity, isNull);
        expect(noted.kind, SecurityCheckKind.dns);
        expect(noted.name, probe.name);
        expect(noted.detail, contains('dns.example'));
        // What the probe saw is kept, not thrown away.
        expect(noted.detail, contains(probe.detail));
        expect(noted.detail, isNot(contains('automatic')));
      });
    }

    test('strict mode: a probe that never ran keeps its own cause', () {
      const blocked = SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.dns,
        name: 'DNS Integrity',
        cause: UnavailableCause.network,
        detail: 'The lookup timed out.',
      );
      final noted = WifiScanService.annotateDnsWithPrivateDns(
        blocked,
        const ConnectionSnapshot(
            platform: 'android',
            privateDnsActive: true,
            privateDnsServer: 'dns.example'),
      );
      expect(noted.status, SecurityCheckStatus.unavailable);
      expect(noted.cause, UnavailableCause.network);
      expect(noted.detail, startsWith(blocked.detail));
      expect(noted.detail, contains('dns.example'));
      expect(noted.detail, contains('bypass'));
    });

    test('a blank server name is automatic mode', () {
      for (final server in <String>['', '  ']) {
        final noted = WifiScanService.annotateDnsWithPrivateDns(
          _dnsPassed,
          ConnectionSnapshot(
              platform: 'android',
              privateDnsActive: true,
              privateDnsServer: server),
        );
        expect(noted.status, SecurityCheckStatus.passed);
        expect(noted.detail, contains('automatic'));
      }
    });

    test("automatic mode says the network's resolver still answers", () {
      final noted = WifiScanService.annotateDnsWithPrivateDns(
        _dnsPassed,
        const ConnectionSnapshot(platform: 'android', privateDnsActive: true),
      );
      expect(noted.detail, startsWith(_dnsPassed.detail));
      expect(noted.detail, contains('automatic'));
      expect(noted.detail, isNot(contains('bypass')));
    });

    test('automatic mode keeps the verdict: a failure stays a failure', () {
      final noted = WifiScanService.annotateDnsWithPrivateDns(
        _dnsFailed,
        const ConnectionSnapshot(platform: 'android', privateDnsActive: true),
      );
      expect(noted.status, SecurityCheckStatus.failed);
      expect(noted.severity, FindingSeverity.critical);
      expect(noted.kind, SecurityCheckKind.dns);
      expect(noted.name, _dnsFailed.name);
    });
  });

  group('adjustTlsForClockSkew', () {
    final now = DateTime.utc(2026, 12, 11, 12);

    for (final (label, skew, direction, amount) in <(String, Duration, String, String)>[
      ('exactly 24 hours ahead', const Duration(hours: 24), 'ahead of', '1 day'),
      ('exactly 24 hours behind', -const Duration(hours: 24), 'behind', '1 day'),
      ('3 days ahead', const Duration(days: 3), 'ahead of', '3 days'),
      ('400 days behind', -const Duration(days: 400), 'behind', '400 days'),
    ]) {
      test('a rejected certificate with the clock $label is "fix your clock"',
          () {
        final adjusted = WifiScanService.adjustTlsForClockSkew(
          _tlsFailed,
          serverDate: now.subtract(skew),
          deviceNow: now,
        );
        expect(adjusted.status, SecurityCheckStatus.unavailable);
        expect(adjusted.cause, UnavailableCause.device);
        expect(adjusted.severity, isNull);
        expect(adjusted.kind, SecurityCheckKind.tls);
        expect(adjusted.name, _tlsFailed.name);
        expect(adjusted.detail, contains(direction));
        expect(adjusted.detail, contains(amount));
        expect(adjusted.detail, contains(_tlsFailed.detail));
      });
    }

    for (final skew in <Duration>[
      Duration.zero,
      const Duration(hours: 23, minutes: 59),
      -const Duration(hours: 23, minutes: 59),
    ]) {
      test('a skew of $skew leaves the rejection standing', () {
        expect(
          WifiScanService.adjustTlsForClockSkew(
            _tlsFailed,
            serverDate: now.subtract(skew),
            deviceNow: now,
          ),
          equals(_tlsFailed),
        );
      });
    }

    test('only a failed check is adjusted', () {
      for (final tls in <SecurityCheckModel>[_tlsPassed, _tlsBlocked]) {
        expect(
          WifiScanService.adjustTlsForClockSkew(
            tls,
            serverDate: now.subtract(const Duration(days: 5)),
            deviceNow: now,
          ),
          equals(tls),
        );
      }
    });

    test('without a server date nothing is adjusted', () {
      expect(
        WifiScanService.adjustTlsForClockSkew(
          _tlsFailed,
          serverDate: null,
          deviceNow: now,
        ),
        equals(_tlsFailed),
      );
    });
  });

  group('mergeVpnEvidence', () {
    test('without an OS answer the interface heuristic stands unchanged', () {
      const noOs = ConnectionSnapshot(platform: 'android');
      for (final tunnel in <SecurityCheckModel>[
        _tunnelOn,
        _tunnelOff,
        _tunnelUnknown,
      ]) {
        expect(WifiScanService.mergeVpnEvidence(tunnel, noOs), equals(tunnel));
      }
    });

    test('an OS-confirmed VPN is present whatever the heuristic saw', () {
      const os = ConnectionSnapshot(platform: 'android', vpnActive: true);
      for (final tunnel in <SecurityCheckModel>[
        _tunnelOn,
        _tunnelOff,
        _tunnelUnknown,
      ]) {
        final merged = WifiScanService.mergeVpnEvidence(tunnel, os);
        expect(merged.status, SecurityCheckStatus.informational);
        expect(merged.kind, SecurityCheckKind.vpn);
        expect(merged.name, tunnel.name);
        expect(merged.present, isTrue, reason: tunnel.detail);
      }
    });

    test('the OS evidence is quoted when the native side gave it', () {
      final merged = WifiScanService.mergeVpnEvidence(
        _tunnelOn,
        const ConnectionSnapshot(
          platform: 'android',
          vpnActive: true,
          vpnEvidence: 'active network has TRANSPORT_VPN',
        ),
      );
      expect(merged.detail, contains('active network has TRANSPORT_VPN'));
      expect(merged.detail, contains(_tunnelOn.detail));
    });

    test('OS says no VPN but a tunnel exists: absent, and says why', () {
      final merged = WifiScanService.mergeVpnEvidence(
        _tunnelOn,
        const ConnectionSnapshot(platform: 'android', vpnActive: false),
      );
      expect(merged.status, SecurityCheckStatus.informational);
      expect(merged.present, isFalse);
      expect(merged.detail, contains(_tunnelOn.detail));
      expect(merged.detail, contains('does not carry'));
    });

    test('OS says no VPN: absent whatever else the heuristic saw', () {
      const os = ConnectionSnapshot(
        platform: 'android',
        vpnActive: false,
        vpnEvidence: 'active network has no TRANSPORT_VPN',
      );
      for (final tunnel in <SecurityCheckModel>[_tunnelOff, _tunnelUnknown]) {
        final merged = WifiScanService.mergeVpnEvidence(tunnel, os);
        expect(merged.present, isFalse);
        expect(merged.detail, contains('active network has no TRANSPORT_VPN'));
      }
    });

    test(
      'an OS-confirmed VPN is not followed by "no VPN" from the heuristic',
      () {
        final merged = WifiScanService.mergeVpnEvidence(
          _tunnelOff,
          const ConnectionSnapshot(platform: 'android', vpnActive: true),
        );
        expect(merged.present, isTrue);
        expect(merged.detail, isNot(contains('not going through a VPN')));
      },
    );
  });

  group('checkProxy', () {
    test('an unreadable configuration is unknown, with the reason', () {
      const reason = 'This build has no native connection reader.';
      final check = WifiScanService.checkProxy(
          const ConnectionSnapshot.unavailable(reason));
      expect(check.status, SecurityCheckStatus.informational);
      expect(check.kind, SecurityCheckKind.proxy);
      expect(check.present, isNull);
      expect(check.detail, contains(reason));
    });

    test('proxyKnown false is unknown even if a proxy field slipped through',
        () {
      final check = WifiScanService.checkProxy(const ConnectionSnapshot(
          platform: 'android', httpProxy: 'proxy.corp:8080'));
      expect(check.present, isNull);
    });

    test('a PAC file is reported with its URL', () {
      final check = WifiScanService.checkProxy(const ConnectionSnapshot(
        platform: 'android',
        proxyKnown: true,
        pacUrl: 'http://wpad.corp/wpad.dat',
      ));
      expect(check.present, isTrue);
      expect(check.detail, contains('http://wpad.corp/wpad.dat'));
    });

    test('a PAC file and a proxy are both named', () {
      final check = WifiScanService.checkProxy(const ConnectionSnapshot(
        platform: 'android',
        proxyKnown: true,
        pacUrl: 'http://wpad.corp/wpad.dat',
        httpProxy: 'proxy.corp:8080',
      ));
      expect(check.present, isTrue);
      expect(check.detail, contains('http://wpad.corp/wpad.dat'));
      expect(check.detail, contains('proxy.corp:8080'));
    });

    for (final (platform, route) in <(String, String?)>[
      ('android', null),
      // Android reads the Wi-Fi network's own proxy, whatever the route.
      ('android', 'vpn'),
      ('android', 'cellular'),
      ('ios', 'wifi'),
    ]) {
      test('on $platform over $route an HTTP proxy is reported with its address',
          () {
        final check = WifiScanService.checkProxy(ConnectionSnapshot(
          platform: platform,
          defaultRoute: route,
          proxyKnown: true,
          httpProxy: 'proxy.corp:8080',
        ));
        expect(check.status, SecurityCheckStatus.informational);
        expect(check.present, isTrue);
        expect(check.detail, contains('proxy.corp:8080'));
      });
    }

    for (final (route, phrase) in <(String?, String)>[
      ('vpn', 'your VPN, not this Wi-Fi'),
      ('cellular', 'mobile data, not this Wi-Fi'),
      ('ethernet', 'a wired connection, not this Wi-Fi'),
      ('other', 'another connection, not this Wi-Fi'),
      (null, 'could not be read'),
    ]) {
      test('on iOS over $route the Wi-Fi proxy is unknown, set or not', () {
        for (final proxy in <String?>['proxy.corp:8080', null]) {
          final check = WifiScanService.checkProxy(ConnectionSnapshot(
            platform: 'ios',
            defaultRoute: route,
            proxyKnown: true,
            httpProxy: proxy,
            pacUrl: proxy == null ? null : 'http://wpad.corp/wpad.dat',
          ));
          expect(check.status, SecurityCheckStatus.informational);
          expect(check.present, isNull, reason: 'proxy $proxy');
          expect(check.detail, contains(phrase));
          expect(check.detail, isNot(contains('proxy.corp')));
        }
      });
    }

    test('a readable configuration with nothing set is absent', () {
      final check = WifiScanService.checkProxy(
          const ConnectionSnapshot(platform: 'android', proxyKnown: true));
      expect(check.status, SecurityCheckStatus.informational);
      expect(check.kind, SecurityCheckKind.proxy);
      expect(check.present, isFalse);
    });
  });

  group('probePathOf', () {
    const unbound = WifiBinding(bound: false);
    const bound = WifiBinding(bound: true, wifiFound: true, defaultRoute: 'cellular');
    ConnectionSnapshot android(String? route) =>
        ConnectionSnapshot(platform: 'android', defaultRoute: route);
    ConnectionSnapshot ios(String? route) =>
        ConnectionSnapshot(platform: 'ios', defaultRoute: route);

    for (final (label, binding, connection, expected)
        in <(String, WifiBinding, ConnectionSnapshot, ProbePath?)>[
      ('bound to the Wi-Fi, whatever the route', bound, android('cellular'),
          ProbePath.wifi),
      ('bound, with nothing read', bound,
          const ConnectionSnapshot.unavailable('no reader'), ProbePath.wifi),
      ('Android default route wifi', unbound, android('wifi'), ProbePath.wifi),
      ('Android default route vpn', unbound, android('vpn'), ProbePath.vpn),
      ('Android default route cellular', unbound, android('cellular'),
          ProbePath.otherNetwork),
      ('Android default route ethernet', unbound, android('ethernet'),
          ProbePath.otherNetwork),
      ('Android default route other', unbound, android('other'),
          ProbePath.otherNetwork),
      ('Android with no route', unbound, android(null), null),
      ('Android with an unrecognised route', unbound, android('bluetooth'),
          null),
      ('iOS default route wifi', unbound, ios('wifi'), ProbePath.wifi),
      ('iOS default route vpn', unbound, ios('vpn'), ProbePath.vpn),
      ('iOS default route cellular', unbound, ios('cellular'),
          ProbePath.otherNetwork),
      ('iOS "other" is left unknown', unbound, ios('other'), null),
      (
        "the binding's route outranks the snapshot's",
        const WifiBinding(bound: false, defaultRoute: 'cellular'),
        android('wifi'),
        ProbePath.otherNetwork,
      ),
      (
        "the binding's wifi route outranks a snapshot saying cellular",
        const WifiBinding(bound: false, defaultRoute: 'wifi'),
        android('cellular'),
        ProbePath.wifi,
      ),
      (
        'nothing bound and nothing read',
        const WifiBinding.none('Binding exists only on Android.'),
        const ConnectionSnapshot.unavailable('no reader'),
        null,
      ),
    ]) {
      test(label, () {
        expect(
          WifiScanService.probePathOf(binding: binding, connection: connection),
          expected,
        );
      });
    }

    test(
      "a blank binding route does not hide the snapshot's route",
      () {
        // ConnectionSnapshot drops a blank route; the binding must not let
        // one through to outrank a route that was actually read.
        expect(
          WifiScanService.probePathOf(
            binding: const WifiBinding(bound: false, defaultRoute: ''),
            connection: android('cellular'),
          ),
          ProbePath.otherNetwork,
        );
      },
    );
  });

  group('offWifi', () {
    for (final (route, phrase) in <(String?, String)>[
      ('cellular', 'mobile data'),
      ('ethernet', 'a wired connection'),
      ('other', 'another network'),
      ('vpn', 'your VPN'),
      (null, 'another network'),
    ]) {
      test('over $route the probe is unavailable and names "$phrase"', () {
        final moved = WifiScanService.offWifi(_dnsPassed, route);
        expect(moved.status, SecurityCheckStatus.unavailable);
        expect(moved.cause, UnavailableCause.notOverWifi);
        expect(moved.kind, _dnsPassed.kind);
        expect(moved.name, _dnsPassed.name);
        expect(moved.detail, contains(phrase));
        // What it saw over the other network is kept, not thrown away.
        expect(moved.detail, contains(_dnsPassed.detail));
      });

      test('over $route a blocked probe does not repeat what it blamed', () {
        final moved = WifiScanService.offWifi(_tlsBlocked, route);
        expect(moved.status, SecurityCheckStatus.unavailable);
        expect(moved.cause, UnavailableCause.notOverWifi);
        expect(moved.detail, contains(phrase));
        expect(moved.detail, isNot(contains(_tlsBlocked.detail)));
        expect(moved.detail, isNot(contains('it found')));
      });

      test('over $route a failure is not a finding about the Wi-Fi', () {
        final moved = WifiScanService.offWifi(_tlsFailed, route);
        expect(moved.status, SecurityCheckStatus.unavailable);
        expect(moved.severity, isNull);
        expect(moved.cause, UnavailableCause.notOverWifi);
        expect(moved.detail, contains(_tlsFailed.detail));
      });
    }

    test('a VPN is not described as the phone leaving the Wi-Fi', () {
      // The VPN runs over the Wi-Fi, so "the phone is not using the Wi-Fi for
      // internet" would be untrue there.
      final moved = WifiScanService.offWifi(_dnsPassed, 'vpn');
      expect(moved.detail, isNot(contains('not using the Wi-Fi')));
    });
  });

  group('reads that do not answer', () {
    test('a stalled interface list is a VPN readout with no verdict', () {
      final check = WifiScanService.vpnOverBudget();

      expect(check.kind, SecurityCheckKind.vpn);
      expect(check.informational, isTrue);
      expect(check.present, isNull);
      expect(check.detail, contains('VPN state unknown'));
    });

    test('a stalled access-point scan is unavailable, and says why', () {
      final scan = WifiScanService.scanOverBudget();

      expect(scan.status, ApScanStatus.unavailable);
      expect(scan.isOk, isFalse);
      expect(scan.accessPoints, isEmpty);
      expect(scan.reason, contains('did not finish'));
    });

    test('a stalled scan leaves the evil-twin check unavailable, not passed',
        () {
      final service = WifiScanService(_CountingGate());
      final check = service.detectEvilTwin(
        WifiScanService.scanOverBudget(),
        _on('Home', bssid: 'a4:2b:b0:00:00:01'),
      );

      expect(check.status, SecurityCheckStatus.unavailable);
      expect(check.cause, UnavailableCause.platform);
      expect(check.detail, contains('did not finish'));
    });
  });

  group('WifiScanService instance', () {
    late _CountingGate gate;
    late WifiScanService service;

    setUp(() {
      gate = _CountingGate();
      service = WifiScanService(gate);
    });

    test('construction does no I/O and asks for no permission', () {
      // A plain test has no Flutter binding, so any platform-channel call made
      // while constructing would already have thrown in setUp.
      expect(gate.reads, 0);
      expect(gate.requests, 0);
    });

    group('checkEncryption', () {
      /// What each tier must produce. Covering every tier is itself tested,
      /// so a new tier cannot ship ungraded by accident.
      const expected = <WifiSecurityTier, (SecurityCheckStatus, FindingSeverity?)>{
        WifiSecurityTier.open: (SecurityCheckStatus.failed, FindingSeverity.critical),
        WifiSecurityTier.oweTransition: (
          SecurityCheckStatus.failed,
          FindingSeverity.critical,
        ),
        WifiSecurityTier.wep: (SecurityCheckStatus.failed, FindingSeverity.critical),
        WifiSecurityTier.wpa: (SecurityCheckStatus.failed, FindingSeverity.warning),
        WifiSecurityTier.owe: (SecurityCheckStatus.passed, null),
        WifiSecurityTier.wapi: (SecurityCheckStatus.passed, null),
        WifiSecurityTier.wpa2: (SecurityCheckStatus.passed, null),
        WifiSecurityTier.wpa2wpa3: (SecurityCheckStatus.passed, null),
        WifiSecurityTier.wpa3: (SecurityCheckStatus.passed, null),
        WifiSecurityTier.enterprise: (SecurityCheckStatus.passed, null),
        WifiSecurityTier.enterprise192: (SecurityCheckStatus.passed, null),
        WifiSecurityTier.personal: (SecurityCheckStatus.passed, null),
        WifiSecurityTier.unknown: (SecurityCheckStatus.unavailable, null),
      };

      test('the table covers every tier', () {
        expect(expected.keys.toSet(), WifiSecurityTier.values.toSet());
      });

      for (final MapEntry(key: tier, value: (status, severity))
          in expected.entries) {
        test('${tier.name} -> ${status.name}'
            '${severity == null ? '' : ' (${severity.name})'}', () {
          final check = service.checkEncryption(
            WifiInfoModel(
              securityTier: tier,
              securityType: 'Label for ${tier.name}',
              securitySource: SecuritySource.advertised,
              capabilitiesRaw: '[CAPS]',
            ),
          );
          expect(check.kind, SecurityCheckKind.encryption);
          expect(check.status, status);
          expect(check.severity, severity);
          switch (tier) {
            case WifiSecurityTier.unknown:
              expect(check.credit, isNull);
              expect(check.cause, UnavailableCause.platform);
            case WifiSecurityTier.personal:
              // Encrypted, grade unknown: passes without inventing points.
              expect(check.credit, isNull);
              expect(check.ungraded, isTrue);
            default:
              expect(check.ungraded, isFalse);
              expect(check.credit,
                  CalculateSecurityScoreUseCase.encryptionCreditOf(tier));
          }
        });
      }

      test('open links earn nothing at all', () {
        for (final tier in <WifiSecurityTier>[
          WifiSecurityTier.open,
          WifiSecurityTier.oweTransition,
        ]) {
          final check = service.checkEncryption(WifiInfoModel(
            securityTier: tier,
            securityType: tier.name,
            securitySource: SecuritySource.advertised,
            capabilitiesRaw: _open,
          ));
          expect(check.credit, 0.0, reason: tier.name);
        }
      });

      test('an unknown tier carries the cause it was given', () {
        for (final cause in UnavailableCause.values) {
          final check = service.checkEncryption(
            const WifiInfoModel(),
            unavailableCause: cause,
          );
          expect(check.status, SecurityCheckStatus.unavailable);
          expect(check.cause, cause);
        }
      });

      test('an unknown tier explains itself with the reason it was given', () {
        final check = service.checkEncryption(const WifiInfoModel(
          securityUnavailableReason: 'Location permission denied.',
        ));
        expect(check.detail, contains('Location permission denied.'));
      });

      test('an unknown tier without a reason still says something', () {
        final check = service.checkEncryption(const WifiInfoModel());
        expect(check.detail, isNotEmpty);
      });

      test('a type only the OS reported names the OS as the source', () {
        final check = service.checkEncryption(
          _resolved(negotiated: NegotiatedSecurity.sae),
          reportedBy: 'Android',
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('Reported by Android'));
        expect(check.detail, isNot(contains('advertised')));
      });

      test('a negotiated type matched to the scan quotes both sources', () {
        final check = service.checkEncryption(
          _resolved(
            negotiated: NegotiatedSecurity.psk,
            matched: _ap('a4:2b:b0:00:00:01'),
          ),
          reportedBy: 'Android',
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('Reported by Android'));
        expect(check.detail, contains('advertised'));
        expect(check.detail, contains(_wpa2));
      });

      test('a type read only from the scan says it was advertised', () {
        final check = service.checkEncryption(
          _resolved(matched: _ap('a4:2b:b0:00:00:01')),
          reportedBy: 'Android',
        );
        expect(check.detail, contains('advertised'));
        expect(check.detail, contains(_wpa2));
        expect(check.detail, isNot(contains('Reported by')));
      });

      test('without a platform name the OS is named generically', () {
        final check = service.checkEncryption(
          _resolved(negotiated: NegotiatedSecurity.sae),
        );
        expect(check.detail, contains('the operating system'));
      });

      test("iOS's personal type passes ungraded and says why", () {
        final check = service.checkEncryption(
          _resolved(negotiated: NegotiatedSecurity.personal),
          reportedBy: 'iOS',
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.ungraded, isTrue);
        expect(check.credit, isNull);
        expect(check.detail, contains('iOS'));
        expect(check.detail, contains('not graded'));
      });

      test('Android PSK with no matching scan entry passes ungraded', () {
        final check = service.checkEncryption(
          _resolved(negotiated: NegotiatedSecurity.psk),
          reportedBy: 'Android',
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.ungraded, isTrue);
      });

      test(
        'Android PSK is not described as possibly WPA3',
        () {
          // Android reports WPA3-Personal as SAE, so PSK already rules it out.
          final check = service.checkEncryption(
            _resolved(negotiated: NegotiatedSecurity.psk),
            reportedBy: 'Android',
          );
          expect(check.detail, isNot(contains('WPA3')));
        },
      );

      test('a WPA3-SAE scan entry without MFP tokens is not called PMF absent',
          () {
        // Android 7-11 never print [MFPR]/[MFPC], and SAE requires PMF, so a
        // missing token there measures nothing (audit F8).
        final check = service.checkEncryption(
          _resolved(
            matched: _ap('a4:2b:b0:00:00:01', caps: '[RSN-SAE-CCMP][ESS]'),
          ),
          reportedBy: 'Android',
        );
        expect(check.detail, isNot(contains('PMF absent')));
      });

      test('Android PSK on a legacy WPA access point is a warning', () {
        final check = service.checkEncryption(
          _resolved(
            negotiated: NegotiatedSecurity.psk,
            matched: _ap('a4:2b:b0:00:00:01', caps: '[WPA-PSK-TKIP][ESS]'),
          ),
          reportedBy: 'Android',
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.warning);
      });

      test('an open link the OS reported is critical', () {
        final check = service.checkEncryption(
          _resolved(negotiated: NegotiatedSecurity.open),
          reportedBy: 'Android',
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.critical);
      });

      test('Enhanced Open passes with partial credit', () {
        final check = service.checkEncryption(
          _resolved(negotiated: NegotiatedSecurity.owe),
          reportedBy: 'Android',
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.isPartialCredit, isTrue);
      });

      for (final (pmf, phrase) in <(PmfState, String?)>[
        (PmfState.requiredByAp, 'PMF required'),
        (PmfState.capable, 'PMF capable'),
        (PmfState.absent, 'PMF absent'),
        (PmfState.unknown, null),
      ]) {
        test('PMF ${pmf.name} is ${phrase == null ? 'not mentioned' : 'reported'}',
            () {
          final check = service.checkEncryption(WifiInfoModel(
            securityTier: WifiSecurityTier.wpa2,
            securityType: 'WPA2-PSK',
            securitySource: SecuritySource.advertised,
            capabilitiesRaw: _wpa2,
            pmf: pmf,
          ));
          if (phrase == null) {
            expect(check.detail, isNot(contains('PMF')));
          } else {
            expect(check.detail, contains(phrase));
          }
        });
      }

      test('the radio figures that were measured are quoted', () {
        final check = service.checkEncryption(const WifiInfoModel(
          securityTier: WifiSecurityTier.wpa3,
          securityType: 'WPA3-SAE',
          securitySource: SecuritySource.negotiated,
          band: '5 GHz',
          channel: 36,
          signalDbm: -60,
        ));
        expect(check.detail, contains('5 GHz'));
        expect(check.detail, contains('channel 36'));
        expect(check.detail, contains('-60 dBm'));
      });

      test('WPS is mentioned only when the access point advertises it', () {
        for (final (wps, mentioned) in <(bool?, bool)>[
          (true, true),
          (false, false),
          (null, false),
        ]) {
          final check = service.checkEncryption(WifiInfoModel(
            securityTier: WifiSecurityTier.wpa2,
            securityType: 'WPA2-PSK',
            securitySource: SecuritySource.advertised,
            capabilitiesRaw: _wpa2,
            wpsAdvertised: wps,
          ));
          expect(check.detail.contains('WPS'), mentioned, reason: 'wps $wps');
        }
      });
    });

    group('detectEvilTwin', () {
      for (final (status, cause) in <(ApScanStatus, UnavailableCause)>[
        (ApScanStatus.permissionDenied, UnavailableCause.permission),
        (ApScanStatus.locationServiceDisabled, UnavailableCause.permission),
        (ApScanStatus.unsupportedPlatform, UnavailableCause.platform),
        (ApScanStatus.unavailable, UnavailableCause.platform),
      ]) {
        test('a ${status.name} scan is unavailable (${cause.name})', () {
          final check = service.detectEvilTwin(
            ApScanResult(status: status, reason: 'Why: ${status.name}.'),
            _on('Home', bssid: 'a4:2b:b0:00:00:01'),
          );
          expect(check.kind, SecurityCheckKind.evilTwin);
          expect(check.status, SecurityCheckStatus.unavailable);
          expect(check.cause, cause);
          expect(check.detail, contains('Why: ${status.name}.'));
        });
      }

      test('a failed scan without a reason still says something', () {
        final check = service.detectEvilTwin(
          const ApScanResult(status: ApScanStatus.unavailable),
          _on('Home'),
        );
        expect(check.status, SecurityCheckStatus.unavailable);
        expect(check.detail, isNotEmpty);
      });

      test('without the network name it is unavailable', () {
        for (final ssid in <String?>[null, '', '   ']) {
          final check = service.detectEvilTwin(
            _scan(<ApSnapshot>[_ap('a4:2b:b0:00:00:01')]),
            _on(ssid, bssid: 'a4:2b:b0:00:00:01'),
          );
          expect(check.status, SecurityCheckStatus.unavailable,
              reason: 'ssid [$ssid]');
          expect(check.cause, UnavailableCause.platform);
        }
      });

      test('nothing in the scan matches the name or the BSSID: unavailable',
          () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('3c:84:6a:00:00:01', ssid: 'Neighbour'),
            _ap('3c:84:6a:00:00:02', ssid: 'Other'),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.unavailable);
        expect(check.cause, UnavailableCause.platform);
        expect(check.detail, contains('2 scanned'));
      });

      test('one access point with the name passes', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01'),
            _ap('3c:84:6a:00:00:01', ssid: 'Neighbour', caps: _open),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('exactly one'));
      });

      test('a dual-band router with one manufacturer prefix passes', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', frequency: 2437),
            _ap('a4:2b:b0:00:00:02', frequency: 5180),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('dual-band or mesh'));
        expect(check.detail, contains('a4:2b:b0'));
      });

      test('the connected access point is not counted twice', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', frequency: 2437),
            _ap('a4:2b:b0:00:00:02', frequency: 5180),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:02'),
        );
        expect(check.detail, contains('2 access points'));
      });

      test('a locally administered guest or extra-band BSSID passes', () {
        // a6:2b:b0 is a4:2b:b0 with the locally-administered bit set.
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:11:22:33', frequency: 2437),
            _ap('a6:2b:b0:11:22:34', frequency: 5180),
          ]),
          _on('Home', bssid: 'a4:2b:b0:11:22:33'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, isNot(contains('more than one manufacturer')));
      });

      test('two manufacturers with the same security pass, with a note', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01'),
            _ap('3c:84:6a:00:00:01', frequency: 5180),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.severity, isNull);
        expect(check.detail, contains('more than one manufacturer'));
        expect(check.detail, contains('a4:2b:b0'));
        expect(check.detail, contains('3c:84:6a'));
      });

      for (final (label, openCaps) in <(String, String)>[
        ('an open radio', _open),
        ('an OWE-transition open radio', _oweTransitionOpen),
      ]) {
        test('$label beside an encrypted one is critical', () {
          final check = service.detectEvilTwin(
            _scan(<ApSnapshot>[
              _ap('a4:2b:b0:00:00:01'),
              _ap('de:ad:be:ef:00:01', caps: openCaps, level: -35),
            ]),
            _on('Home', bssid: 'a4:2b:b0:00:00:01'),
          );
          expect(check.status, SecurityCheckStatus.failed);
          expect(check.severity, FindingSeverity.critical);
          expect(check.detail, contains('de:ad:be:ef:00:01'));
          expect(check.detail, contains('open'));
        });
      }

      test('a radio of unreadable capabilities is not "encrypted"', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: _open),
            _ap('a4:2b:b0:00:00:02', caps: '[RSN-?-CCMP][ESS]'),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.failed, isFalse);
      });

      // Android 7-13 do not reliably print [MFPR]/[MFPC], so unless the
      // Android level is known a missing flag means "unknown", not "absent",
      // and cannot be one half of a downgrade. detectEvilTwin is not given
      // the Android level, so these radios are compared without it.
      test('a missing PMF flag of unknown meaning is not a downgrade', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: _wpa2PmfRequired, frequency: 2437),
            _ap('a4:2b:b0:00:00:02', caps: _wpa2, frequency: 5180),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
      });

      test('PMF required beside PMF capable is not a downgrade', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: _wpa2PmfRequired, frequency: 2437),
            _ap('a4:2b:b0:00:00:02',
                caps: '[RSN-PSK-CCMP][ESS][MFPC]', frequency: 5180),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
      });

      test('PMF required on a 6 GHz radio is not a downgrade', () {
        // 6 GHz mandates WPA3 and PMF, so a WPA2 2.4 GHz radio beside it is
        // an ordinary tri-band router.
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: _wpa2, frequency: 2437),
            _ap('a4:2b:b0:00:00:03', caps: _wpa3, frequency: 5975),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
      });

      test('PMF required on an Enhanced Open radio is not a downgrade', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: _wpa2, frequency: 2437),
            _ap('a4:2b:b0:00:00:02', caps: _owe, frequency: 5180),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
      });

      test('a visible open AP using a hidden network\'s name is critical', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: ''),
            _ap('de:ad:be:ef:00:01', ssid: 'Corp', caps: _open, level: -40),
          ]),
          _on('Corp', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.critical);
        expect(check.detail, contains('hidden'));
        expect(check.detail, contains('de:ad:be:ef:00:01'));
      });

      test("a visible secured AP using a hidden network's name is a warning",
          () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: ''),
            _ap('de:ad:be:ef:00:01', ssid: 'Corp', level: -40),
          ]),
          _on('Corp', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.warning);
        expect(check.detail, contains('hidden'));
      });

      test('a hidden network with no visible lookalike passes', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: ''),
            _ap('3c:84:6a:00:00:01', ssid: 'Neighbour', caps: _open),
          ]),
          _on('Corp', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
      });

      test(
          'a connected BSSID missing from the scan, of unknown type, is '
          'unavailable', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[_ap('a4:2b:b0:00:00:01')]),
          _on('Home', bssid: 'a4:2b:b0:00:00:99'),
        );
        expect(check.status, SecurityCheckStatus.unavailable);
        expect(check.cause, UnavailableCause.platform);
        expect(check.detail, contains('a4:2b:b0:00:00:99'));
        expect(check.detail, contains('not in the scan'));
      });

      test('a missing connected BSSID is mentioned in a finding too', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01'),
            _ap('de:ad:be:ef:00:01', caps: _open),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:99'),
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.detail, contains('a4:2b:b0:00:00:99'));
      });

      test('no BSSID at all is not reported as a missing one', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[_ap('a4:2b:b0:00:00:01')]),
          _on('Home'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, isNot(contains('not in the scan')));
      });

      test('names are matched without surrounding spaces on either side', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Home '),
            _ap('a4:2b:b0:00:00:02', ssid: ' Home', frequency: 5180),
          ]),
          _on('  Home  ', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('2 access points'));
      });

      test(
        'an Enhanced Open transition pair is not an evil twin',
        () {
          // Transition mode is one network: an open radio that advertises the
          // name and points to an OWE radio, usually hidden, which modern
          // phones join. Android prints an OWE_TRANSITION group on both
          // halves. Each layout below is how the scan can list the pair.
          final flagged = <String>[
            for (final (layout, oweSsid) in <(String, String)>[
              ('OWE radio hidden', ''),
              ('OWE radio revealed under the same name', 'Cafe'),
              ('OWE radio revealed under its own name', 'Cafe-OWE'),
            ])
              if (service.detectEvilTwin(
                _scan(<ApSnapshot>[
                  _ap('a4:2b:b0:00:00:01',
                      ssid: 'Cafe', caps: _oweTransitionOpen),
                  _ap('a4:2b:b0:00:00:02',
                      ssid: oweSsid, caps: _oweTransitionOwe),
                ]),
                _on('Cafe', bssid: 'a4:2b:b0:00:00:02'),
              )
                  case final check when check.failed)
                '$layout: ${check.severity?.name}',
          ];
          expect(flagged, isEmpty);
        },
      );

      test('reading the scan never asks for permission', () {
        service.detectEvilTwin(
          _scan(<ApSnapshot>[_ap('a4:2b:b0:00:00:01')]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        service.checkEncryption(const WifiInfoModel());
        expect(gate.reads, 0);
        expect(gate.requests, 0);
      });
    });
  });

  group('WifiInfoModel', () {
    group('from', () {
      final matched = ApSnapshot(
        ssid: 'Home',
        bssid: 'a4:2b:b0:01:02:03',
        capabilities: '[RSN-PSK-CCMP][ESS][WPS]',
        level: -48,
        frequency: 5180,
        channelWidthMhz: 80,
        standard: '802.11ax (WiFi 6)',
      );

      test('a matched access point supplies the radio figures', () {
        final security = SecurityResolver.resolve(
          negotiated: NegotiatedSecurity.psk,
          advertised: WifiCapabilityParser.parse(matched.capabilities),
        );
        final info = WifiInfoModel.from(
          ssid: 'Home',
          bssid: matched.bssid,
          ipAddress: '192.168.1.23',
          gatewayIp: '192.168.1.1',
          subnetMask: '255.255.255.0',
          matchedAp: matched,
          security: security,
          securityUnavailableReason: 'Dropped once the type is known.',
          connectionRssi: -70,
          connectionFrequencyMhz: 2412,
          connectionStandard: '802.11n (WiFi 4)',
          privateDnsActive: true,
          privateDnsServer: 'dns.example',
          probePath: ProbePath.wifi,
        );

        expect(info.ssid, 'Home');
        expect(info.bssid, matched.bssid);
        expect(info.ipAddress, '192.168.1.23');
        expect(info.gatewayIp, '192.168.1.1');
        expect(info.subnetMask, '255.255.255.0');
        expect(info.securityTier, WifiSecurityTier.wpa2);
        expect(info.securityType, security.label);
        expect(info.securitySource, SecuritySource.negotiated);
        expect(info.isSecured, isTrue);
        expect(info.cipher, security.cipher);
        expect(info.pmf, security.pmf);
        expect(info.capabilitiesRaw, matched.capabilities);
        expect(info.wpsAdvertised, isTrue);
        // The matched scan entry wins over the connection's own figures.
        expect(info.signalDbm, -48);
        expect(info.frequencyMhz, 5180);
        expect(info.channel, 36);
        expect(info.band, '5 GHz');
        expect(info.channelWidthMhz, 80);
        expect(info.standard, '802.11ax (WiFi 6)');
        expect(info.privateDnsActive, isTrue);
        expect(info.privateDnsServer, 'dns.example');
        expect(info.probePath, ProbePath.wifi);
        expect(info.securityUnavailableReason, isNull);
      });

      test('without a matched access point the connection supplies them', () {
        final info = WifiInfoModel.from(
          ssid: 'Home',
          bssid: 'a4:2b:b0:01:02:03',
          ipAddress: null,
          gatewayIp: null,
          subnetMask: null,
          matchedAp: null,
          security: SecurityResolver.resolve(negotiated: NegotiatedSecurity.sae),
          securityUnavailableReason: null,
          connectionRssi: -61,
          connectionFrequencyMhz: 2437,
          connectionStandard: '802.11ax (WiFi 6)',
        );

        expect(info.securityTier, WifiSecurityTier.wpa3);
        expect(info.securitySource, SecuritySource.negotiated);
        expect(info.signalDbm, -61);
        expect(info.frequencyMhz, 2437);
        expect(info.channel, 6);
        expect(info.band, '2.4 GHz');
        expect(info.standard, '802.11ax (WiFi 6)');
        // Only a scan result can show these, so none is invented.
        expect(info.channelWidthMhz, isNull);
        expect(info.capabilitiesRaw, isNull);
        expect(info.wpsAdvertised, isNull);
        expect(info.pmf, PmfState.unknown);
        expect(info.cipher, isNull);
      });

      test('an unknown type leaves every security field empty, with why', () {
        final info = WifiInfoModel.from(
          ssid: null,
          bssid: null,
          ipAddress: null,
          gatewayIp: null,
          subnetMask: null,
          matchedAp: null,
          security: ResolvedSecurity.unknown,
          securityUnavailableReason: 'Location permission denied.',
        );

        expect(info.securityTier, WifiSecurityTier.unknown);
        expect(info.securitySource, SecuritySource.none);
        expect(info.securityType, isNull);
        expect(info.isSecured, isNull);
        expect(info.cipher, isNull);
        expect(info.pmf, PmfState.unknown);
        expect(info.wpsAdvertised, isNull);
        expect(info.securityUnavailableReason, 'Location permission denied.');
        expect(info.signalDbm, isNull);
        expect(info.frequencyMhz, isNull);
        expect(info.channel, isNull);
        expect(info.band, isNull);
        expect(info.standard, isNull);
        expect(info.privateDnsActive, isNull);
        expect(info.probePath, isNull);
      });

      for (final (tier, secured) in <(WifiSecurityTier, bool?)>[
        (WifiSecurityTier.unknown, null),
        (WifiSecurityTier.open, false),
        (WifiSecurityTier.oweTransition, false),
        (WifiSecurityTier.owe, true),
        (WifiSecurityTier.wep, true),
        (WifiSecurityTier.wpa, true),
        (WifiSecurityTier.wpa2, true),
        (WifiSecurityTier.wpa2wpa3, true),
        (WifiSecurityTier.wpa3, true),
        (WifiSecurityTier.personal, true),
        (WifiSecurityTier.enterprise, true),
        (WifiSecurityTier.enterprise192, true),
        (WifiSecurityTier.wapi, true),
      ]) {
        test('isSecured is $secured for ${tier.name}', () {
          final info = WifiInfoModel.from(
            ssid: 'Home',
            bssid: null,
            ipAddress: null,
            gatewayIp: null,
            subnetMask: null,
            matchedAp: null,
            security: ResolvedSecurity(
              tier: tier,
              label: tier.name,
              source: tier == WifiSecurityTier.unknown
                  ? SecuritySource.none
                  : SecuritySource.negotiated,
            ),
            securityUnavailableReason: null,
          );
          expect(info.isSecured, secured);
        });
      }
    });

    group('withProbePath', () {
      // Every field set to something other than its default, so a field the
      // copy forgot would show up as a difference.
      const full = WifiInfoModel(
        ssid: 'Home',
        bssid: 'a4:2b:b0:01:02:03',
        ipAddress: '192.168.1.23',
        gatewayIp: '192.168.1.1',
        subnetMask: '255.255.255.0',
        securityType: 'WPA2-PSK',
        isSecured: true,
        cipher: 'CCMP (AES-128)',
        securityTier: WifiSecurityTier.wpa2,
        securitySource: SecuritySource.negotiated,
        pmf: PmfState.capable,
        capabilitiesRaw: '[RSN-PSK-CCMP][ESS][MFPC]',
        signalDbm: -54,
        frequencyMhz: 5180,
        channel: 36,
        band: '5 GHz',
        channelWidthMhz: 80,
        standard: '802.11ax (WiFi 6)',
        wpsAdvertised: false,
        offersTkip: false,
        securityVersionReported: true,
        privateDnsActive: true,
        privateDnsServer: 'dns.example',
        probePath: ProbePath.wifi,
        securityUnavailableReason: 'kept verbatim',
      );

      test('the fixture sets every field', () {
        expect(full.props, everyElement(isNotNull));
      });

      for (final path in <ProbePath?>[ProbePath.vpn, ProbePath.otherNetwork, null]) {
        test('records $path and keeps every other field', () {
          final moved = full.withProbePath(path);

          expect(moved, isA<WifiInfoModel>());
          expect(moved.probePath, path);
          final before = full.props;
          final after = moved.props;
          expect(after.length, before.length);
          final changed = <int>[
            for (var i = 0; i < before.length; i++)
              if (before[i] != after[i]) i,
          ];
          expect(changed, <int>[before.indexOf(ProbePath.wifi)]);
        });
      }

      test('recording the same path changes nothing', () {
        expect(full.withProbePath(ProbePath.wifi), equals(full));
      });
    });
  });

  group('integration fixes', () {
    late WifiScanService service;
    setUp(() => service = WifiScanService(_CountingGate()));

    group('detectEvilTwin with the Android level', () {
      // A WPA2 radio that prints no PMF flags beside one that requires PMF.
      List<ApSnapshot> pair() => <ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: _wpa2PmfRequired),
            _ap('a4:2b:b0:00:00:02', caps: _wpa2, frequency: 5180),
          ];

      test('Android 14+ reads a missing flag as absent: a PMF downgrade', () {
        final check = service.detectEvilTwin(
          _scan(pair()),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
          sdkInt: 34,
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.warning);
        expect(check.detail, contains('management-frame protection'));
      });

      test('Android 13 and older prove nothing by a missing flag', () {
        for (final sdkInt in <int?>[null, 30, 33]) {
          final check = service.detectEvilTwin(
            _scan(pair()),
            _on('Home', bssid: 'a4:2b:b0:00:00:01'),
            sdkInt: sdkInt,
          );
          expect(check.status, SecurityCheckStatus.passed, reason: '$sdkInt');
        }
      });

      test('an open radio has no PMF to downgrade', () {
        // Open beside encrypted is still flagged, but as an open mix, and
        // the PMF reason must not be invented for the open radio.
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: _wpa2PmfRequired),
            _ap('a4:2b:b0:00:00:02', caps: _open),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
          sdkInt: 34,
        );
        expect(check.severity, FindingSeverity.critical);
        expect(check.detail, isNot(contains('management-frame protection')));
      });
    });

    group('Enhanced Open transition networks', () {
      test('the pair passes and is described as one network', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _oweTransitionOpen),
            _ap('a4:2b:b0:00:00:02', ssid: '', caps: _oweTransitionOwe),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:02'),
          sdkInt: 34,
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('Enhanced Open transition network'));
      });

      test('a plain open lookalike beside the pair is still critical', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _oweTransitionOpen),
            _ap('a4:2b:b0:00:00:02', ssid: '', caps: _oweTransitionOwe),
            _ap('de:ad:be:ef:00:03', ssid: 'Cafe', caps: _open),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:02'),
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.critical);
        expect(check.detail, contains('de:ad:be:ef:00:03'));
        // The paired open face is not reported as the lookalike.
        expect(check.detail, isNot(contains('a4:2b:b0:00:00:01')));
      });

      test('an open face without the encrypted face is an ordinary open AP',
          () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _oweTransitionOpen),
            _ap('a4:2b:b0:00:00:02', ssid: 'Cafe', caps: _wpa2),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:02'),
        );
        expect(check.severity, FindingSeverity.critical);
      });
    });

    group('checkEncryption', () {
      test('TKIP still accepted costs credit but keeps the pass', () {
        final matched = _ap('a4:2b:b0:00:00:01',
            caps: '[WPA-PSK-CCMP+TKIP][WPA2-PSK-CCMP+TKIP][RSN-PSK-CCMP+TKIP][ESS]');
        final info = _resolved(
            negotiated: NegotiatedSecurity.psk, matched: matched);
        expect(info.offersTkip, isTrue);
        final check = service.checkEncryption(info, reportedBy: 'Android');
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.credit, closeTo(0.85 - 0.25, 1e-9));
        expect(check.detail, contains('TKIP'));
      });

      test('TKIP never pushes a tier below plain WPA', () {
        expect(
          CalculateSecurityScoreUseCase.encryptionCreditOf(
              WifiSecurityTier.wpa,
              tkipOffered: true),
          0.30,
        );
        expect(
          CalculateSecurityScoreUseCase.encryptionCreditOf(
              WifiSecurityTier.wep,
              tkipOffered: true),
          0.10,
        );
        expect(
          CalculateSecurityScoreUseCase.encryptionCreditOf(
              WifiSecurityTier.enterprise,
              tkipOffered: true),
          closeTo(0.75, 1e-9),
        );
      });

      test('an 802.1X link with no reported version passes ungraded', () {
        for (final (negotiated, reporter, mentions) in [
          (NegotiatedSecurity.eap, 'Android', 'WPA- or WPA2-Enterprise'),
          (NegotiatedSecurity.enterprise, 'iOS', 'WPA3-Enterprise'),
        ]) {
          final info = _resolved(negotiated: negotiated);
          expect(info.securityVersionReported, isFalse);
          final check = service.checkEncryption(info, reportedBy: reporter);
          expect(check.status, SecurityCheckStatus.passed, reason: reporter);
          expect(check.ungraded, isTrue, reason: reporter);
          expect(check.credit, isNull, reason: reporter);
          expect(check.detail, contains(mentions), reason: reporter);
        }
      });

      test('WPA3-Enterprise and Passpoint keep their grade', () {
        for (final negotiated in [
          NegotiatedSecurity.eapWpa3,
          NegotiatedSecurity.passpoint,
        ]) {
          final info = _resolved(negotiated: negotiated);
          expect(info.securityVersionReported, isTrue);
          final check = service.checkEncryption(info, reportedBy: 'Android');
          expect(check.ungraded, isFalse, reason: '$negotiated');
          expect(check.credit, 1.0, reason: '$negotiated');
        }
      });

      test('iOS personal names all three versions', () {
        final check = service.checkEncryption(
          _resolved(negotiated: NegotiatedSecurity.personal),
          reportedBy: 'iOS',
        );
        expect(check.detail, contains('WPA, WPA2 or WPA3'));
      });
    });

    group('whySecurityUnknown', () {
      const scan = ApScanResult(status: ApScanStatus.ok, accessPoints: []);

      test('Android -1 is quoted as unknown', () {
        final why = WifiScanService.whySecurityUnknown(
          scan: scan,
          connection: const ConnectionSnapshot(
              platform: 'android', sdkInt: 33, securityTypeCode: -1),
          bssid: null,
          advertised: null,
        );
        expect(why.reason, contains('as unknown'));
      });

      test('an unmapped Android code is quoted as such', () {
        final why = WifiScanService.whySecurityUnknown(
          scan: scan,
          connection: const ConnectionSnapshot(
              platform: 'android', sdkInt: 35, securityTypeCode: 99),
          bssid: null,
          advertised: null,
        );
        expect(why.reason, contains('code 99'));
        expect(why.reason, isNot(contains('as unknown')));
      });

      test('an empty capabilities string is not quoted as uninterpretable',
          () {
        final why = WifiScanService.whySecurityUnknown(
          scan: scan,
          connection: const ConnectionSnapshot(platform: 'android'),
          bssid: 'a4:2b:b0:00:00:01',
          advertised: WifiCapabilityParser.parse(''),
        );
        expect(why.reason, contains('no security capabilities'));
        expect(why.reason, isNot(contains('""')));
      });
    });

    group('adjustTlsForClockSkew', () {
      final now = DateTime.utc(2026, 12, 11, 12);
      final skewed = now.subtract(const Duration(days: 3));

      test('a critical failure with a skewed clock names both causes', () {
        final adjusted = WifiScanService.adjustTlsForClockSkew(
          _tlsFailed,
          serverDate: skewed,
          deviceNow: now,
        );
        expect(adjusted.unavailable, isTrue);
        expect(adjusted.cause, UnavailableCause.device);
        expect(adjusted.detail, contains('faking'));
        expect(adjusted.detail, contains('do not trust this network'));
      });

      test('a warning means some site verified, so the clock is right', () {
        const partial = SecurityCheckModel.failed(
          kind: SecurityCheckKind.tls,
          name: 'TLS Certificate',
          severity: FindingSeverity.warning,
          detail: 'Some sites verified and others did not.',
        );
        final adjusted = WifiScanService.adjustTlsForClockSkew(
          partial,
          serverDate: skewed,
          deviceNow: now,
        );
        expect(adjusted, same(partial));
      });
    });

    test('probePathOf never lets a blank binding route hide a real one', () {
      for (final blank in <String>['', '   ']) {
        expect(
          WifiScanService.probePathOf(
            binding: WifiBinding(bound: false, defaultRoute: blank),
            connection: const ConnectionSnapshot(
                platform: 'android', defaultRoute: 'cellular'),
          ),
          ProbePath.otherNetwork,
        );
      }
    });
  });

  group('detectEvilTwin review fixes', () {
    late WifiScanService service;
    setUp(() => service = WifiScanService(_CountingGate()));

    /// A connection whose own security type the platform reported.
    WifiInfoModel joined(
      String bssid,
      WifiSecurityTier tier,
      String type, {
      String ssid = 'Home',
      int? frequency,
    }) =>
        WifiInfoModel(
          ssid: ssid,
          bssid: bssid,
          securityTier: tier,
          securityType: type,
          frequencyMhz: frequency,
        );

    // 6 GHz allows neither open networks nor OWE transition mode, so a
    // tri-band Enhanced Open network runs OWE alone there, under the same
    // name and without the transition element.
    group('Enhanced Open on 6 GHz', () {
      const sixGhz = 5975;

      test('a device on the 6 GHz OWE radio of a tri-band network passes', () {
        final flagged = <String>[
          for (final (layout, openCaps) in <(String, String)>[
            ('open faces of OWE transition', _oweTransitionOpen),
            ('plain open radios', _open),
          ])
            if (service.detectEvilTwin(
              _scan(<ApSnapshot>[
                _ap('a4:2b:b0:00:00:01',
                    ssid: 'Cafe', caps: openCaps, frequency: 2437),
                _ap('a4:2b:b0:00:00:02',
                    ssid: '', caps: _oweTransitionOwe, frequency: 2437),
                _ap('a4:2b:b0:00:00:03',
                    ssid: 'Cafe', caps: openCaps, frequency: 5180),
                _ap('a4:2b:b0:00:00:05',
                    ssid: 'Cafe', caps: _owe, frequency: sixGhz),
              ]),
              _on('Cafe', bssid: 'a4:2b:b0:00:00:05'),
              sdkInt: 34,
            )
                case final check when !check.passed)
              '$layout: ${check.status.name} ${check.severity?.name}',
        ];
        expect(flagged, isEmpty);
      });

      test('the pass says why the 6 GHz radio runs Enhanced Open only', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _oweTransitionOpen),
            _ap('a4:2b:b0:00:00:05',
                ssid: 'Cafe', caps: _owe, frequency: sixGhz),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:05'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('Enhanced Open transition network'));
        expect(check.detail, contains('6 GHz does not allow open networks'));
      });

      test('a locally administered BSSID derived from the same prefix pairs',
          () {
        // a6:2b:b0 is a4:2b:b0 with the locally-administered bit set. Either
        // side may carry the derived address.
        final flagged = <String>[
          for (final (openBssid, oweBssid) in <(String, String)>[
            ('a6:2b:b0:00:00:01', 'a4:2b:b0:00:00:05'),
            ('a4:2b:b0:00:00:01', 'a6:2b:b0:00:00:05'),
          ])
            if (service.detectEvilTwin(
              _scan(<ApSnapshot>[
                _ap(openBssid, ssid: 'Cafe', caps: _open),
                _ap(oweBssid, ssid: 'Cafe', caps: _owe, frequency: sixGhz),
              ]),
              _on('Cafe', bssid: oweBssid),
            )
                case final check when !check.passed)
              '$openBssid beside $oweBssid: ${check.severity?.name}',
        ];
        expect(flagged, isEmpty);
      });

      test('an open radio of another manufacturer is still critical', () {
        for (final stranger in <String>[
          'de:ad:be:ef:00:09',
          // Locally administered, but not derived from a4:2b:b0.
          '5e:11:22:33:44:55',
        ]) {
          final check = service.detectEvilTwin(
            _scan(<ApSnapshot>[
              _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _oweTransitionOpen),
              _ap('a4:2b:b0:00:00:05',
                  ssid: 'Cafe', caps: _owe, frequency: sixGhz),
              _ap(stranger, ssid: 'Cafe', caps: _open, level: -35),
            ]),
            _on('Cafe', bssid: 'a4:2b:b0:00:00:05'),
          );
          expect(check.status, SecurityCheckStatus.failed, reason: stranger);
          expect(check.severity, FindingSeverity.critical, reason: stranger);
          expect(check.detail, contains(stranger));
        }
      });

      test('off 6 GHz, an OWE radio without the transition element pairs with '
          'nothing', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _open),
            _ap('a4:2b:b0:00:00:02',
                ssid: 'Cafe', caps: _owe, frequency: 5180),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:02'),
        );
        expect(check.severity, FindingSeverity.critical);
      });

      test('a device on an open radio of a tri-band network is not flagged',
          () {
        // The encryption check reports the open link; this one only asks
        // whether the open radio is a copy, and it is the network's own.
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _open),
            _ap('a4:2b:b0:00:00:03',
                ssid: 'Cafe', caps: _open, frequency: 5180),
            _ap('a4:2b:b0:00:00:05',
                ssid: 'Cafe', caps: _owe, frequency: sixGhz),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('Enhanced Open'));
      });
    });

    group('Enhanced Open halves of different manufacturers (#16)', () {
      const open = 'de:ad:be:ef:00:03';
      const owe = 'a4:2b:b0:00:00:02';
      const mutual = <String, String>{open: owe, owe: open};

      List<ApSnapshot> pair({String oweSsid = ''}) => <ApSnapshot>[
            _ap(open, ssid: 'Cafe', caps: _oweTransitionOpen),
            _ap(owe, ssid: oweSsid, caps: _oweTransitionOwe),
          ];

      test('halves that announce each other are a warning, not critical', () {
        // Joined to the open half, a hidden encrypted half is not among the
        // radios with this name, so only the named layout is compared there.
        for (final (joined, oweSsid) in <(String, String)>[
          (owe, ''),
          (owe, 'Cafe'),
          (open, 'Cafe'),
        ]) {
          {
            final check = service.detectEvilTwin(
              _scan(pair(oweSsid: oweSsid)),
              _on('Cafe', bssid: joined),
              owePartners: mutual,
            );
            final why = 'joined $joined, encrypted half named "$oweSsid"';
            expect(check.status, SecurityCheckStatus.failed, reason: why);
            expect(check.severity, FindingSeverity.warning, reason: why);
            expect(check.detail, contains('different manufacturers'),
                reason: why);
          }
        }
      });

      test('without the announcements it stays critical, as before', () {
        final check = service.detectEvilTwin(
          _scan(pair()),
          _on('Cafe', bssid: owe),
        );
        expect(check.severity, FindingSeverity.critical);
      });

      test('a one-sided claim changes nothing: a clone can name the real '
          'radio, but the real radio does not name the clone', () {
        for (final oneSided in <Map<String, String>>[
          {open: owe},
          {owe: open},
          {open: owe, owe: 'a4:2b:b0:00:00:01'},
        ]) {
          final check = service.detectEvilTwin(
            _scan(pair()),
            _on('Cafe', bssid: owe),
            owePartners: oneSided,
          );
          expect(check.severity, FindingSeverity.critical,
              reason: '$oneSided');
        }
      });

      test('a clone beside an announced pair is still critical, and named',
          () {
        const clone = '5e:11:22:33:44:55';
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            ...pair(),
            _ap(clone, ssid: 'Cafe', caps: _open, level: -35),
          ]),
          _on('Cafe', bssid: owe),
          owePartners: {...mutual, clone: owe},
        );
        expect(check.severity, FindingSeverity.critical);
        expect(check.detail, contains(clone));
      });

      test('a pair that announces itself beside the WPA2 network this device '
          'joined is still critical', () {
        // Both radios may be the attacker's: their agreeing with each other
        // says nothing about the network this device is on.
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:09', ssid: 'Cafe'),
            ...pair(oweSsid: 'Cafe'),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:09'),
          owePartners: mutual,
        );
        expect(check.severity, FindingSeverity.critical);
      });

      test('halves of one manufacturer pass with or without announcements',
          () {
        const sameOpen = 'a4:2b:b0:00:00:01';
        for (final partners in <Map<String, String>>[
          const {},
          {sameOpen: owe, owe: sameOpen},
        ]) {
          final check = service.detectEvilTwin(
            _scan(<ApSnapshot>[
              _ap(sameOpen, ssid: 'Cafe', caps: _oweTransitionOpen),
              _ap(owe, ssid: '', caps: _oweTransitionOwe),
            ]),
            _on('Cafe', bssid: owe),
            owePartners: partners,
          );
          expect(check.status, SecurityCheckStatus.passed);
        }
      });
    });

    group('Enhanced Open faces need the same installation', () {
      test('a transition open face of another manufacturer is critical', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _oweTransitionOpen),
            _ap('a4:2b:b0:00:00:02', ssid: '', caps: _oweTransitionOwe),
            _ap('de:ad:be:ef:00:03', ssid: 'Cafe', caps: _oweTransitionOpen),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:02'),
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.critical);
        expect(check.detail, contains('de:ad:be:ef:00:03'));
        expect(check.detail, isNot(contains('a4:2b:b0:00:00:01')));
      });

      test('an Enhanced Open pair beside the encrypted radio this device '
          'joined is critical', () {
        // The pair is one network, but its open face still shares a name with
        // the WPA2 network this device is on: the classic trap.
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _oweTransitionOpen),
            _ap('a4:2b:b0:00:00:02', ssid: 'Cafe', caps: _oweTransitionOwe),
            _ap('a4:2b:b0:00:00:09', ssid: 'Cafe', frequency: 5180),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:09'),
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.critical);
        expect(check.detail, contains('open while another is encrypted'));
      });

      test('on an encrypted face, its own open faces are never half of a mix',
          () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _oweTransitionOpen),
            _ap('a4:2b:b0:00:00:02', ssid: 'Cafe', caps: _oweTransitionOwe),
            _ap('a4:2b:b0:00:00:09', ssid: 'Cafe', frequency: 5180),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:02'),
        );
        expect(check.failed, isFalse);
      });
    });

    // While it scans, Android asks for a saved hidden network by name, so the
    // network's own radios answer with the name beside their unnamed beacons.
    group('hidden network siblings', () {
      test('Android 10-11 keep both entries: the network is not its own '
          'lookalike', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: ''),
            _ap('a4:2b:b0:00:00:01', ssid: 'Corp'),
            _ap('a4:2b:b0:00:00:02', ssid: '', frequency: 5180),
            _ap('a4:2b:b0:00:00:02', ssid: 'Corp', frequency: 5180),
          ]),
          _on('Corp', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('2 access points'));
        expect(check.detail, contains('dual-band or mesh'));
      });

      test('Android 12-13 keep the last entry: a named sibling passes', () {
        final flagged = <String>[
          for (final (layout, aps) in <(String, List<ApSnapshot>)>[
            (
              'connected radio unnamed, sibling named',
              <ApSnapshot>[
                _ap('a4:2b:b0:00:00:01', ssid: ''),
                _ap('a4:2b:b0:00:00:02', ssid: 'Corp', frequency: 5180),
              ],
            ),
            (
              'connected radio named, sibling unnamed',
              <ApSnapshot>[
                _ap('a4:2b:b0:00:00:01', ssid: 'Corp'),
                _ap('a4:2b:b0:00:00:02', ssid: '', frequency: 5180),
              ],
            ),
            (
              'sibling on a locally administered BSSID',
              <ApSnapshot>[
                _ap('a4:2b:b0:11:22:33', ssid: ''),
                _ap('a6:2b:b0:11:22:34', ssid: 'Corp', frequency: 5180),
              ],
            ),
          ])
            if (service.detectEvilTwin(
              _scan(aps),
              _on('Corp', bssid: aps.first.bssid),
            )
                case final check when !check.passed)
              '$layout: ${check.severity?.name}',
        ];
        expect(flagged, isEmpty);
      });

      test('only the radio of another manufacturer is named a lookalike', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: ''),
            _ap('a4:2b:b0:00:00:02', ssid: 'Corp', frequency: 5180),
            _ap('de:ad:be:ef:00:01', ssid: 'Corp', level: -40),
          ]),
          _on('Corp', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.warning);
        expect(check.detail, contains('de:ad:be:ef:00:01'));
        expect(check.detail, isNot(contains('a4:2b:b0:00:00:02')));
      });

      test('an open radio with the same prefix is still critical', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: ''),
            _ap('a4:2b:b0:00:00:02', ssid: 'Corp', caps: _open),
          ]),
          _on('Corp', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.critical);
      });
    });

    group('the pass detail names the settings it read', () {
      test('radios encrypted in different ways: encryption on every one', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: _wpa2),
            _ap('a4:2b:b0:00:00:03', caps: _wpa3, frequency: 5975),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('encryption on every one of them'));
      });

      test('an open radio beside an open transition face is not encrypted',
          () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: _open),
            _ap('a4:2b:b0:00:00:02',
                caps: _oweTransitionOpen, frequency: 5180),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('different security settings'));
        expect(check.detail, isNot(contains('encryption')));
      });

      test('a radio whose settings could not be read is named', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: _wpa2),
            _ap('a4:2b:b0:00:00:03', caps: _wpa2, frequency: 5200),
            _ap('a4:2b:b0:00:00:02',
                caps: '[RSN-?-CCMP][ESS]', frequency: 5180),
          ]),
          _on('Home', bssid: 'a4:2b:b0:00:00:01'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('different security settings'));
        expect(
          check.detail,
          contains('could not read the security settings of '
              'a4:2b:b0:00:00:02'),
        );
        expect(check.detail, isNot(contains('encryption on every one')));
      });

      // A comparison needs two sides, so "not a duplicate" would be a claim
      // about something never compared.
      test('fewer than two readable radios: unavailable, not passed', () {
        for (final (caps, read) in <(String, String)>[
          ('[RSN-?-CCMP][ESS]', 'none of them'),
          (_wpa2, 'only one of them'),
        ]) {
          final check = service.detectEvilTwin(
            _scan(<ApSnapshot>[
              _ap('a4:2b:b0:00:00:01', caps: caps),
              _ap('a4:2b:b0:00:00:02',
                  caps: '[RSN-?-CCMP][ESS]', frequency: 5180),
            ]),
            _on('Home', bssid: 'a4:2b:b0:00:00:01'),
          );
          expect(check.status, SecurityCheckStatus.unavailable, reason: caps);
          expect(check.cause, UnavailableCause.platform);
          expect(check.detail, contains(read));
          expect(check.detail, isNot(contains('not a duplicate')));
        }
      });

      test('a missing connection beside one unreadable radio: unavailable',
          () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', caps: '[RSN-?-CCMP][ESS]'),
          ]),
          joined('a4:2b:b0:00:00:99', WifiSecurityTier.wpa2, 'WPA2-PSK'),
        );
        expect(check.status, SecurityCheckStatus.unavailable);
        expect(check.detail, isNot(contains('different security settings')));
      });

      test('an Enhanced Open pass names the radio it could not read', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _oweTransitionOpen),
            _ap('a4:2b:b0:00:00:02', ssid: 'Cafe', caps: _oweTransitionOwe),
            _ap('a4:2b:b0:00:00:07',
                ssid: 'Cafe', caps: '[RSN-?-CCMP][ESS]', frequency: 5180),
          ]),
          _on('Cafe', bssid: 'a4:2b:b0:00:00:02'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(
          check.detail,
          contains('could not read the security settings of '
              'a4:2b:b0:00:00:07'),
        );
      });
    });

    group('the connected access point missing from the scan', () {
      test('its own type joins the comparison: SAE beside an open radio is '
          'critical', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[_ap('a4:2b:b0:00:00:01', caps: _open)]),
          joined('a4:2b:b0:00:00:99', WifiSecurityTier.wpa3, 'WPA3-SAE'),
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.critical);
        expect(check.detail, contains('a4:2b:b0:00:00:99'));
        expect(check.detail, contains('WPA3-SAE'));
      });

      test('a known type passes without claiming exactly one access point',
          () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[_ap('a4:2b:b0:00:00:01')]),
          joined('a4:2b:b0:00:00:99', WifiSecurityTier.wpa2, 'WPA2-PSK'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, isNot(contains('exactly one')));
        expect(check.detail, contains('2 access points'));
        expect(check.detail, contains('a4:2b:b0:00:00:99'));
        expect(
          check.detail,
          contains('The security type the phone reports for it, WPA2-PSK, '
              'stands in for it.'),
        );
      });

      test('a failure counts and lists the missing access point alike', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[_ap('a4:2b:b0:00:00:01', caps: _open)]),
          joined('a4:2b:b0:00:00:99', WifiSecurityTier.wpa3, 'WPA3-SAE'),
        );
        expect(check.detail, contains('2 access points: a4:2b:b0:00:00:01'));
        expect(check.detail,
            contains('a4:2b:b0:00:00:99 WPA3-SAE, missing from the scan'));
      });

      test('its manufacturer prefix counts in the comparison', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[_ap('3c:84:6a:00:00:01')]),
          joined('a4:2b:b0:00:00:99', WifiSecurityTier.wpa2, 'WPA2-PSK'),
        );
        expect(check.status, SecurityCheckStatus.passed);
        expect(check.detail, contains('more than one manufacturer'));
        expect(check.detail, contains('a4:2b:b0'));
      });

      test('an OWE link pairs with the open faces of its installation', () {
        final flagged = <String>[
          for (final (layout, frequency) in <(String, int)>[
            // 6 GHz runs Enhanced Open without the transition element.
            ('on 6 GHz', 5975),
            // Off 6 GHz, the open face's transition element shows the
            // network runs transition mode.
            ('on 5 GHz', 5180),
          ])
            if (service.detectEvilTwin(
              _scan(<ApSnapshot>[
                _ap('a4:2b:b0:00:00:01',
                    ssid: 'Cafe', caps: _oweTransitionOpen),
                _ap('a4:2b:b0:00:00:03',
                    ssid: 'Cafe', caps: _oweTransitionOpen, frequency: 5180),
              ]),
              joined('a4:2b:b0:00:00:05', WifiSecurityTier.owe,
                  'Enhanced Open (OWE)',
                  ssid: 'Cafe', frequency: frequency),
            )
                case final check when !check.passed)
              '$layout: ${check.severity?.name}',
        ];
        expect(flagged, isEmpty);
      });

      test('an OWE link beside an open radio of another manufacturer is '
          'critical', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('de:ad:be:ef:00:01', ssid: 'Cafe', caps: _open),
          ]),
          joined('a4:2b:b0:00:00:05', WifiSecurityTier.owe,
              'Enhanced Open (OWE)',
              ssid: 'Cafe', frequency: 5975),
        );
        expect(check.status, SecurityCheckStatus.failed);
        expect(check.severity, FindingSeverity.critical);
      });
    });

    // An attacker can put an Enhanced Open radio of its own beside an open
    // clone. Pairing the two must not excuse the clone: only the open half
    // of the network this device joined is left out.
    group('an open clone beside an Enhanced Open radio of its own', () {
      const real = 'a4:2b:b0:00:00';
      const clone = 'de:ad:be:ef:00:09';
      const osen = '[RSN-OSEN-CCMP][ESS][MFPR][MFPC]';
      const decoy = 'de:ad:be:ef:00:0a';

      for (final (label, decoyCaps, frequency) in <(String, String, int)>[
        ('Enhanced Open on 6 GHz', _owe, 5975),
        ('a transition face on 2.4 GHz', _oweTransitionOwe, 2437),
        ('a Passpoint sign-up radio on 6 GHz', osen, 5975),
      ]) {
        final attacker = <ApSnapshot>[
          _ap(clone, ssid: 'Cafe', caps: _open, level: -35),
          _ap(decoy, ssid: 'Cafe', caps: decoyCaps, frequency: frequency),
        ];

        for (final (where, aps, info) in <(String, List<ApSnapshot>, WifiInfoModel)>[
          (
            'this device on the 6 GHz radio',
            <ApSnapshot>[
              _ap('$real:01', ssid: 'Cafe', caps: _oweTransitionOpen),
              _ap('$real:05', ssid: 'Cafe', caps: _owe, frequency: 5975),
            ],
            _on('Cafe', bssid: '$real:05'),
          ),
          (
            'this device on the hidden transition face',
            <ApSnapshot>[
              _ap('$real:01', ssid: 'Cafe', caps: _oweTransitionOpen),
              _ap('$real:02', ssid: '', caps: _oweTransitionOwe),
            ],
            _on('Cafe', bssid: '$real:02'),
          ),
          (
            'this device on the open face',
            <ApSnapshot>[
              _ap('$real:01', ssid: 'Cafe', caps: _oweTransitionOpen),
              _ap('$real:02', ssid: '', caps: _oweTransitionOwe),
              _ap('$real:05', ssid: 'Cafe', caps: _owe, frequency: 5975),
            ],
            _on('Cafe', bssid: '$real:01'),
          ),
          (
            'the connected radio missing from the scan',
            <ApSnapshot>[
              _ap('$real:01', ssid: 'Cafe', caps: _oweTransitionOpen),
            ],
            joined('$real:05', WifiSecurityTier.owe, 'Enhanced Open (OWE)',
                ssid: 'Cafe', frequency: 5975),
          ),
        ]) {
          test('$label, $where: critical', () {
            final check = service.detectEvilTwin(
                _scan(<ApSnapshot>[...aps, ...attacker]), info);
            expect(check.status, SecurityCheckStatus.failed);
            expect(check.severity, FindingSeverity.critical);
            expect(check.detail, contains(clone));
          });
        }
      }

      test('a Passpoint sign-up radio is not an Enhanced Open face', () {
        final check = service.detectEvilTwin(
          _scan(<ApSnapshot>[
            _ap('$real:01', ssid: 'Cafe', caps: _open),
            _ap('$real:05', ssid: 'Cafe', caps: osen, frequency: 5975),
          ]),
          _on('Cafe', bssid: '$real:05'),
        );
        expect(check.severity, FindingSeverity.critical);
      });
    });

    // Android 10-11 list the hidden beacon and the named answer to the
    // phone's own probe side by side, so one unnamed entry shows the network
    // is hidden.
    group('a clone of a hidden network whose own answer is listed', () {
      for (final (label, clone, more) in <(String, String, List<ApSnapshot>)>[
        ('from another manufacturer', 'de:ad:be:ef:00:01', const []),
        ('from a third manufacturer', '3c:84:6a:00:00:01', const []),
        (
          'on a random address, beside a sibling radio',
          '5e:11:22:33:44:55',
          <ApSnapshot>[
            _ap('a4:2b:b0:00:00:02', ssid: 'Corp', frequency: 5180),
          ],
        ),
      ]) {
        test('$label is a warning, whichever entry comes first', () {
          final own = <ApSnapshot>[
            _ap('a4:2b:b0:00:00:01', ssid: ''),
            _ap('a4:2b:b0:00:00:01', ssid: 'Corp'),
          ];
          for (final entries in [own, own.reversed.toList()]) {
            final check = service.detectEvilTwin(
              _scan(<ApSnapshot>[
                ...entries,
                ...more,
                _ap(clone, ssid: 'Corp', level: -40),
              ]),
              _on('Corp', bssid: 'a4:2b:b0:00:00:01'),
            );
            expect(check.status, SecurityCheckStatus.failed);
            expect(check.severity, FindingSeverity.warning);
            expect(check.detail, contains(clone));
          }
        });
      }
    });

    // OpenWrt numbers its extra interfaces in several bits of the first
    // octet, so one router's addresses do not share a prefix.
    group('an OpenWrt guest Enhanced Open pair', () {
      for (final (label, joinedBssid, oweSsid) in <(String, String, String)>[
        ('with this device on the hidden face', 'a2:2b:b0:12:34:56', ''),
        ('with this device on the open face', 'a6:2b:b0:12:34:56', 'Cafe'),
      ]) {
        test('$label passes', () {
          final check = service.detectEvilTwin(
            _scan(<ApSnapshot>[
              _ap('a6:2b:b0:12:34:56', ssid: 'Cafe', caps: _oweTransitionOpen),
              _ap('a2:2b:b0:12:34:56', ssid: oweSsid, caps: _oweTransitionOwe),
            ]),
            _on('Cafe', bssid: joinedBssid),
          );
          expect(check.status, SecurityCheckStatus.passed);
        });
      }
    });

    test('open bands beside Enhanced Open on 6 GHz are not called a '
        'transition network', () {
      final check = service.detectEvilTwin(
        _scan(<ApSnapshot>[
          _ap('a4:2b:b0:00:00:01', ssid: 'Cafe', caps: _open),
          _ap('a4:2b:b0:00:00:05', ssid: 'Cafe', caps: _owe, frequency: 5975),
        ]),
        _on('Cafe', bssid: 'a4:2b:b0:00:00:05'),
      );
      expect(check.status, SecurityCheckStatus.passed);
      expect(check.detail, isNot(contains('transition')));
      expect(check.detail, contains('Only the 6 GHz radio encrypts traffic'));
    });
  });

  group('sameInstallation', () {
    for (final (a, b, expected) in <(String, String, bool)>[
      ('a4:2b:b0:00:00:01', 'a4:2b:b0:99:99:99', true),
      ('a6:2b:b0:00:00:01', 'a4:2b:b0:00:00:05', true),
      // OpenWrt: same last five octets, locally administered.
      ('a6:2b:b0:12:34:56', 'a2:2b:b0:12:34:56', true),
      ('a4:2b:b0:12:34:56', 'a2:2b:b0:12:34:56', true),
      // Two burned-in addresses of different manufacturers stay apart.
      ('a4:2b:b0:12:34:56', 'a8:2b:b0:12:34:56', false),
      ('a6:2b:b0:12:34:56', 'a2:2b:b0:12:34:57', false),
      ('a4:2b:b0:00:00:01', 'de:ad:be:ef:00:09', false),
    ]) {
      test('$a and $b -> $expected', () {
        expect(WifiScanService.sameInstallation(a, b), expected);
        expect(WifiScanService.sameInstallation(b, a), expected);
      });
    }
  });
}
