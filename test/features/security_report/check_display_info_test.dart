import 'package:checkmywifi/core/constants/app_strings.dart';
import 'package:checkmywifi/features/security_report/domain/check_display_info.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_check.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_verdict.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/domain/usecases/calculate_security_score_usecase.dart';
import 'package:checkmywifi/features/wifi_scan/domain/usecases/evaluate_security_verdict.dart';
import 'package:flutter_test/flutter_test.dart';

SecurityCheck _check(
  SecurityCheckKind kind,
  SecurityCheckStatus status, {
  FindingSeverity? severity,
  UnavailableCause? cause,
  double? credit,
  bool ungraded = false,
  bool? present,
}) =>
    SecurityCheck(
      kind: kind,
      name: kind.name,
      status: status,
      detail: 'detail',
      severity: severity,
      cause: cause,
      credit: credit,
      ungraded: ungraded,
      present: present,
    );

SecurityCheck _encryptionPass(WifiSecurityTier tier) => _check(
      SecurityCheckKind.encryption,
      SecurityCheckStatus.passed,
      credit: CalculateSecurityScoreUseCase.encryptionCreditOf(tier),
    );

/// A clean scan with [overrides] swapped in, read through the real engine,
/// so each card is built exactly as the report builds it. [probePath] and
/// [privateDnsServer] set up the connection the probes ran on; a server
/// means strict Private DNS.
({SecurityVerdict verdict, List<SecurityCheck> checks}) _scan(
  List<SecurityCheck> overrides, {
  WifiSecurityTier tier = WifiSecurityTier.wpa3,
  ProbePath probePath = ProbePath.wifi,
  String? privateDnsServer,
}) {
  final base = [
    _encryptionPass(WifiSecurityTier.wpa3),
    _check(SecurityCheckKind.evilTwin, SecurityCheckStatus.passed),
    _check(SecurityCheckKind.captivePortal, SecurityCheckStatus.passed),
    _check(SecurityCheckKind.dns, SecurityCheckStatus.passed),
    _check(SecurityCheckKind.tls, SecurityCheckStatus.passed),
    _check(SecurityCheckKind.latency, SecurityCheckStatus.passed),
    _check(SecurityCheckKind.vpn, SecurityCheckStatus.informational,
        present: false),
    _check(SecurityCheckKind.proxy, SecurityCheckStatus.informational,
        present: false),
  ];
  final checks = [
    for (final c in base)
      overrides.firstWhere((o) => o.kind == c.kind, orElse: () => c),
  ];
  final verdict = EvaluateSecurityVerdict.evaluate(
    checks: checks,
    wifiInfo: WifiInfo(
      securityTier: tier,
      probePath: probePath,
      privateDnsActive: privateDnsServer == null ? null : true,
      privateDnsServer: privateDnsServer,
    ),
  );
  return (verdict: verdict, checks: checks);
}

/// The card for the check of [kind] in a scan with [overrides].
CheckDisplayInfo _card(
  SecurityCheckKind kind,
  List<SecurityCheck> overrides, {
  WifiSecurityTier tier = WifiSecurityTier.wpa3,
  bool passTier = true,
  ProbePath probePath = ProbePath.wifi,
  String? privateDnsServer,
}) {
  final scan = _scan(overrides,
      tier: tier, probePath: probePath, privateDnsServer: privateDnsServer);
  return CheckDisplayInfo.fromCheck(
    scan.checks.firstWhere((c) => c.kind == kind),
    verdict: scan.verdict,
    tier: passTier ? tier : null,
  );
}

final _portal = _check(
    SecurityCheckKind.captivePortal, SecurityCheckStatus.failed,
    severity: FindingSeverity.warning);

void main() {
  group('partial-credit hint names the scheme, nothing more', () {
    for (final (tier, scheme) in [
      (WifiSecurityTier.wpa2, 'WPA2'),
      (WifiSecurityTier.wpa2wpa3, 'WPA2/WPA3 transition mode'),
      (WifiSecurityTier.wapi, 'WAPI'),
      (WifiSecurityTier.owe, 'Enhanced Open'),
    ]) {
      test('$tier', () {
        final card = _card(SecurityCheckKind.encryption,
            [_encryptionPass(tier)], tier: tier);

        expect(card.isPartialCredit, true);
        expect(card.guidance,
            'WPA3 earns the full weight; this network uses $scheme.');
      });
    }

    test('without a tier it falls back to the generic hint', () {
      final card = _card(
          SecurityCheckKind.encryption, [_encryptionPass(WifiSecurityTier.wpa2)],
          tier: WifiSecurityTier.wpa2, passTier: false);

      expect(card.guidance, AppStrings.checkPartialCreditHint);
    });

    test('never claims the router could do better', () {
      for (final hint in [
        AppStrings.checkPartialCreditHint,
        AppStrings.checkPartialCreditHintFor(AppStrings.schemeWpa2),
      ]) {
        expect(hint, isNot(contains('could')));
        expect(hint, isNot(contains('strongest')));
      }
    });

    test('a full-credit pass needs no guidance', () {
      final card = _card(SecurityCheckKind.encryption, const []);

      expect(card.guidance, isNull);
      expect(card.statusLabel, AppStrings.checkPassed);
    });

  });

  group('an ungraded pass is worded for its kind of link', () {
    CheckDisplayInfo ungradedCard(WifiSecurityTier tier,
            {bool passTier = true}) =>
        _card(
          SecurityCheckKind.encryption,
          [
            _check(SecurityCheckKind.encryption, SecurityCheckStatus.passed,
                ungraded: true),
          ],
          tier: tier,
          passTier: passTier,
        );

    test('a personal link: password, router settings', () {
      final card = ungradedCard(WifiSecurityTier.personal);

      expect(card.statusLabel, AppStrings.checkEncryptedUngraded);
      expect(card.guidance, AppStrings.checkUngradedPersonalHint);
      expect(card.pointsLine, AppStrings.scoreUngraded);
      expect(card.tone, CheckTone.good);
    });

    for (final tier in [
      WifiSecurityTier.enterprise,
      WifiSecurityTier.enterprise192,
    ]) {
      test('$tier: 802.1X sign-in, the administrator, no password', () {
        final card = ungradedCard(tier);

        expect(card.guidance, AppStrings.checkUngradedEnterpriseHint);
        expect(card.guidance, contains('802.1X'));
        expect(card.guidance, isNot(contains('password')));
        expect(card.guidance, isNot(contains('router')));
        expect(card.pointsLine, AppStrings.scoreUngraded);
      });
    }

    test('without a tier: neither a password nor a sign-in is claimed', () {
      final card = ungradedCard(WifiSecurityTier.personal, passTier: false);

      expect(card.guidance, AppStrings.checkUngradedHint);
      expect(card.guidance, isNot(contains('password')));
      expect(card.guidance, isNot(contains('802.1X')));
    });

    test('no line promises a WPA2 or WPA3 floor or names a platform', () {
      for (final hint in [
        AppStrings.checkUngradedHint,
        AppStrings.checkUngradedPersonalHint,
        AppStrings.checkUngradedEnterpriseHint,
      ]) {
        expect(hint, isNot(contains('WPA2')));
        expect(hint, isNot(contains('WPA3')));
        expect(hint, contains('Older'));
        expect(hint, isNot(contains('iPhone')));
        expect(hint, isNot(contains('Android')));
      }
    });
  });

  group('colour follows the verdict', () {
    for (final (label, kind, overrides, tier, tone) in [
      ('WPA2 partial credit', SecurityCheckKind.encryption,
          [_encryptionPass(WifiSecurityTier.wpa2)], WifiSecurityTier.wpa2,
          CheckTone.partial),
      ('Enhanced Open, which the verdict warns about',
          SecurityCheckKind.encryption,
          [_encryptionPass(WifiSecurityTier.owe)], WifiSecurityTier.owe,
          CheckTone.caution),
      ('DNS filtering', SecurityCheckKind.dns,
          [
            _check(SecurityCheckKind.dns, SecurityCheckStatus.failed,
                severity: FindingSeverity.warning)
          ],
          WifiSecurityTier.wpa3, CheckTone.caution),
      ('an intercepted certificate', SecurityCheckKind.tls,
          [
            _check(SecurityCheckKind.tls, SecurityCheckStatus.failed,
                severity: FindingSeverity.critical)
          ],
          WifiSecurityTier.wpa3, CheckTone.critical),
      ('a slow network', SecurityCheckKind.latency,
          [_check(SecurityCheckKind.latency, SecurityCheckStatus.failed)],
          WifiSecurityTier.wpa3, CheckTone.caution),
      ('a proxy in the path', SecurityCheckKind.proxy,
          [
            _check(SecurityCheckKind.proxy, SecurityCheckStatus.informational,
                present: true)
          ],
          WifiSecurityTier.wpa3, CheckTone.caution),
      ('no VPN', SecurityCheckKind.vpn, const <SecurityCheck>[],
          WifiSecurityTier.wpa3, CheckTone.neutral),
      ('a blocked probe', SecurityCheckKind.dns,
          [
            _check(SecurityCheckKind.dns, SecurityCheckStatus.unavailable,
                cause: UnavailableCause.network)
          ],
          WifiSecurityTier.wpa3, CheckTone.neutral),
    ]) {
      test('$label -> $tone', () {
        expect(_card(kind, overrides, tier: tier).tone, tone);
      });
    }
  });

  group('evil-twin advice per severity', () {
    test('critical: disconnect', () {
      final card = _card(SecurityCheckKind.evilTwin, [
        _check(SecurityCheckKind.evilTwin, SecurityCheckStatus.failed,
            severity: FindingSeverity.critical),
      ]);

      expect(card.guidance, AppStrings.reportFixEvilTwin);
      expect(card.guidance, contains('Disconnect'));
    });

    test('no severity reads as critical, as the verdict does', () {
      final card = _card(SecurityCheckKind.evilTwin, [
        _check(SecurityCheckKind.evilTwin, SecurityCheckStatus.failed),
      ]);

      expect(card.guidance, AppStrings.reportFixEvilTwin);
    });

    test('warning: be wary, mesh and extenders do this too', () {
      final card = _card(SecurityCheckKind.evilTwin, [
        _check(SecurityCheckKind.evilTwin, SecurityCheckStatus.failed,
            severity: FindingSeverity.warning),
      ]);

      expect(card.guidance, AppStrings.reportFixEvilTwinSuspicious);
      expect(card.guidance, contains('Mesh'));
      expect(card.guidance, isNot(contains('Disconnect')));
    });
  });

  group('failures behind a sign-in page', () {
    for (final kind in [SecurityCheckKind.tls, SecurityCheckKind.dns]) {
      test('${kind.name}: sign in first, not "do not sign in"', () {
        final card = _card(kind, [
          _portal,
          _check(kind, SecurityCheckStatus.failed,
              severity: FindingSeverity.critical),
        ]);

        expect(card.behindPortal, true);
        expect(card.guidance, AppStrings.checkBehindPortalHint);
        expect(card.tone, CheckTone.caution);
      });
    }

    test('without a portal a certificate failure keeps its own advice', () {
      final card = _card(SecurityCheckKind.tls, [
        _check(SecurityCheckKind.tls, SecurityCheckStatus.failed,
            severity: FindingSeverity.critical),
      ]);

      expect(card.behindPortal, false);
      expect(card.guidance, AppStrings.reportFixTls);
    });

    test('the portal card itself keeps the portal advice', () {
      final card = _card(SecurityCheckKind.captivePortal, [_portal]);

      expect(card.behindPortal, false);
      expect(card.guidance, AppStrings.reportFixCaptivePortal);
    });
  });

  group('checks that could not run', () {
    for (final (cause, hint, points) in [
      (UnavailableCause.network, AppStrings.checkBlockedHint,
          AppStrings.scoreBlocked(15)),
      // The certificate dates come from the network, so the line names the
      // clock and fake certificates both.
      (UnavailableCause.device, AppStrings.checkClockHint,
          AppStrings.scoreExcluded),
      (UnavailableCause.platform, AppStrings.checkUnavailableHint,
          AppStrings.scoreExcluded),
      (UnavailableCause.permission, AppStrings.checkUnavailableHint,
          AppStrings.scoreExcluded),
      // No cause recorded: worded as the score counts it, as zero.
      (null, AppStrings.checkBlockedHint, AppStrings.scoreBlocked(15)),
    ]) {
      test('cause $cause', () {
        final card = _card(SecurityCheckKind.tls, [
          _check(SecurityCheckKind.tls, SecurityCheckStatus.unavailable,
              cause: cause),
        ]);

        expect(card.statusLabel, AppStrings.checkUnavailable);
        expect(card.guidance, hint);
        expect(card.pointsLine, points);
        expect(card.tone, CheckTone.neutral);
      });
    }

    test('the clock line names both causes and blames neither', () {
      expect(AppStrings.checkClockHint, contains('clock is wrong'));
      expect(AppStrings.checkClockHint, contains('fake certificates'));
      expect(AppStrings.checkClockHint, isNot(contains('not the network')));
    });

    test('DNS under strict Private DNS: this network\'s DNS was not tested',
        () {
      final card = _card(
        SecurityCheckKind.dns,
        [
          _check(SecurityCheckKind.dns, SecurityCheckStatus.unavailable,
              cause: UnavailableCause.device),
        ],
        privateDnsServer: 'dns.example.com',
      );

      expect(card.guidance, AppStrings.checkPrivateDnsHint);
      expect(card.pointsLine, AppStrings.scoreExcluded);
    });

    test('another kind stopped by this device keeps the device line', () {
      final card = _card(SecurityCheckKind.latency, [
        _check(SecurityCheckKind.latency, SecurityCheckStatus.unavailable,
            cause: UnavailableCause.device),
      ]);

      expect(card.guidance, AppStrings.checkDeviceHint);
      expect(card.pointsLine, AppStrings.scoreExcluded);
    });
  });

  group('a probe that did not travel over this Wi-Fi', () {
    for (final probePath in [ProbePath.vpn, ProbePath.otherNetwork]) {
      for (final kind in [
        SecurityCheckKind.captivePortal,
        SecurityCheckKind.dns,
        SecurityCheckKind.tls,
        SecurityCheckKind.latency,
      ]) {
        test('${kind.name} over ${probePath.name}: not scored, not blocked',
            () {
          final card = _card(
            kind,
            [
              for (final k in [
                SecurityCheckKind.captivePortal,
                SecurityCheckKind.dns,
                SecurityCheckKind.tls,
                SecurityCheckKind.latency,
              ])
                _check(k, SecurityCheckStatus.unavailable,
                    cause: UnavailableCause.notOverWifi),
            ],
            probePath: probePath,
          );

          expect(card.statusLabel, AppStrings.checkUnavailable);
          expect(card.guidance, AppStrings.checkNotOverWifiHint);
          expect(card.pointsLine, AppStrings.scoreNotOverWifi);
          expect(card.tone, CheckTone.neutral);
        });
      }
    }

    test('its lines never say blocked, zero, or this device', () {
      for (final line in [
        AppStrings.checkNotOverWifiHint,
        AppStrings.scoreNotOverWifi,
      ]) {
        expect(line, contains('this Wi-Fi'));
        expect(line.toLowerCase(), isNot(contains('block')));
        expect(line, isNot(contains('zero')));
        expect(line, isNot(contains(' 0 ')));
        expect(line, isNot(contains('this device')));
      }
    });
  });

  group('readouts', () {
    for (final (kind, present, guidance) in [
      (SecurityCheckKind.proxy, true, AppStrings.reportFixProxy),
      (SecurityCheckKind.proxy, false, null),
      (SecurityCheckKind.proxy, null, null),
      (SecurityCheckKind.vpn, false, AppStrings.reportFixVpn),
      (SecurityCheckKind.vpn, true, null),
      (SecurityCheckKind.vpn, null, null),
    ]) {
      test('${kind.name} present $present', () {
        final card = _card(kind, [
          _check(kind, SecurityCheckStatus.informational, present: present),
        ]);

        expect(card.guidance, guidance);
        expect(card.pointsLine, AppStrings.scoreNotScored);
      });
    }
  });
}
