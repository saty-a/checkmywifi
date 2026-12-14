import 'package:checkmywifi/features/wifi_scan/domain/entities/security_check.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_verdict.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/domain/usecases/calculate_security_score_usecase.dart';
import 'package:checkmywifi/features/wifi_scan/domain/usecases/evaluate_security_verdict.dart';
import 'package:flutter_test/flutter_test.dart';

// ── Check builders ─────────────────────────────────────────────────────────

SecurityCheck _passed(SecurityCheckKind kind,
        {double? credit, bool ungraded = false}) =>
    SecurityCheck(
      kind: kind,
      name: kind.name,
      status: SecurityCheckStatus.passed,
      detail: 'passed',
      credit: credit,
      ungraded: ungraded,
    );

SecurityCheck _failed(SecurityCheckKind kind,
        {FindingSeverity? severity, double? credit}) =>
    SecurityCheck(
      kind: kind,
      name: kind.name,
      status: SecurityCheckStatus.failed,
      detail: 'failed',
      severity: severity,
      credit: credit,
    );

SecurityCheck _unavailable(SecurityCheckKind kind, UnavailableCause? cause) =>
    SecurityCheck(
      kind: kind,
      name: kind.name,
      status: SecurityCheckStatus.unavailable,
      detail: 'could not run',
      cause: cause,
    );

SecurityCheck _readout(SecurityCheckKind kind, bool? present) => SecurityCheck(
      kind: kind,
      name: kind.name,
      status: SecurityCheckStatus.informational,
      detail: 'readout',
      present: present,
    );

/// The encryption check the data source emits for [tier]: the grade travels
/// on the check, and the severity of a failure is the probe's own.
SecurityCheck _encryption(WifiSecurityTier tier) {
  final credit = CalculateSecurityScoreUseCase.encryptionCreditOf(tier);
  return switch (tier) {
    WifiSecurityTier.open ||
    WifiSecurityTier.oweTransition ||
    WifiSecurityTier.wep =>
      _failed(SecurityCheckKind.encryption,
          severity: FindingSeverity.critical, credit: credit),
    WifiSecurityTier.wpa => _failed(SecurityCheckKind.encryption,
        severity: FindingSeverity.warning, credit: credit),
    WifiSecurityTier.personal =>
      _passed(SecurityCheckKind.encryption, ungraded: true),
    WifiSecurityTier.unknown =>
      _unavailable(SecurityCheckKind.encryption, UnavailableCause.platform),
    _ => _passed(SecurityCheckKind.encryption, credit: credit),
  };
}

/// A scan in which everything passed on a WPA3 network, with no VPN and no
/// proxy: the shape that must come out "secure".
List<SecurityCheck> _clean() => [
      _encryption(WifiSecurityTier.wpa3),
      _passed(SecurityCheckKind.evilTwin),
      _passed(SecurityCheckKind.captivePortal),
      _passed(SecurityCheckKind.dns),
      _passed(SecurityCheckKind.tls),
      _passed(SecurityCheckKind.latency),
      _readout(SecurityCheckKind.vpn, false),
      _readout(SecurityCheckKind.proxy, false),
    ];

/// [checks] with each replacement swapped in for the check of its kind.
List<SecurityCheck> _with(
        List<SecurityCheck> checks, List<SecurityCheck> replacements) =>
    [
      for (final check in checks)
        replacements.firstWhere((r) => r.kind == check.kind,
            orElse: () => check),
    ];

List<SecurityCheck> _without(
        List<SecurityCheck> checks, SecurityCheckKind kind) =>
    checks.where((c) => c.kind != kind).toList(growable: false);

WifiInfo _info({
  WifiSecurityTier tier = WifiSecurityTier.wpa3,
  ProbePath? probePath = ProbePath.wifi,
  bool? privateDnsActive,
  String? privateDnsServer,
  bool? wpsAdvertised,
}) =>
    WifiInfo(
      securityTier: tier,
      probePath: probePath,
      privateDnsActive: privateDnsActive,
      privateDnsServer: privateDnsServer,
      wpsAdvertised: wpsAdvertised,
    );

/// Strict Private DNS: the user named a provider.
WifiInfo _strictPrivateDns({ProbePath? probePath = ProbePath.wifi}) => _info(
    probePath: probePath,
    privateDnsActive: true,
    privateDnsServer: 'dns.example');

SecurityVerdict _evaluate(List<SecurityCheck> checks, {WifiInfo? info}) =>
    EvaluateSecurityVerdict.evaluate(checks: checks, wifiInfo: info ?? _info());

/// An encryption result for [tier] on a network that is otherwise clean.
SecurityVerdict _onTier(WifiSecurityTier tier) => _evaluate(
      _with(_clean(), [_encryption(tier)]),
      info: _info(tier: tier),
    );

List<VerdictReasonCode> _codes(SecurityVerdict v) =>
    v.reasons.map((r) => r.code).toList(growable: false);

VerdictReason _reason(SecurityVerdict v, VerdictReasonCode code) =>
    v.reasons.firstWhere((r) => r.code == code);

void main() {
  group('a clean scan', () {
    test('is secure, with nothing to explain', () {
      final verdict = _evaluate(_clean());

      expect(verdict.level, VerdictLevel.secure);
      expect(verdict.reasons, isEmpty);
    });

    test('keeps its reasons in an unmodifiable list', () {
      final verdict = _evaluate(_clean());

      expect(
        () => verdict.reasons.add(const VerdictReason(
            VerdictReasonCode.openNetwork, VerdictTone.critical)),
        throwsUnsupportedError,
      );
    });

    // Neither is required: iOS cannot list access points, and latency is not
    // a security property.
    for (final (label, checks) in [
      ('evil twin unavailable',
          _with(_clean(), [
            _unavailable(SecurityCheckKind.evilTwin, UnavailableCause.platform)
          ])),
      ('evil twin never emitted', _without(_clean(), SecurityCheckKind.evilTwin)),
      ('latency failed',
          _with(_clean(), [_failed(SecurityCheckKind.latency)])),
      ('latency blocked',
          _with(_clean(), [
            _unavailable(SecurityCheckKind.latency, UnavailableCause.network)
          ])),
      ('latency never emitted', _without(_clean(), SecurityCheckKind.latency)),
      ('proxy state unknown',
          _with(_clean(), [_readout(SecurityCheckKind.proxy, null)])),
    ]) {
      test('stays secure with $label', () {
        final verdict = _evaluate(checks);

        expect(verdict.level, VerdictLevel.secure);
        expect(verdict.reasons, isEmpty);
      });
    }
  });

  group('rule 1: a critical finding makes it not secure', () {
    for (final (tier, code) in [
      (WifiSecurityTier.open, VerdictReasonCode.openNetwork),
      (WifiSecurityTier.oweTransition, VerdictReasonCode.openNetwork),
      (WifiSecurityTier.wep, VerdictReasonCode.wepEncryption),
    ]) {
      test('$tier encryption -> $code', () {
        final verdict = _onTier(tier);

        expect(verdict.level, VerdictLevel.notSecure);
        expect(
          verdict.reasons,
          [VerdictReason(code, VerdictTone.critical,
              kind: SecurityCheckKind.encryption)],
        );
      });
    }

    // A failure without a severity falls back to the default for its tier:
    // legacy WPA only cautions, everything else that fails is critical.
    for (final (tier, tone) in [
      (WifiSecurityTier.open, VerdictTone.critical),
      (WifiSecurityTier.wep, VerdictTone.critical),
      (WifiSecurityTier.wpa, VerdictTone.warning),
    ]) {
      test('a $tier failure with no severity reads as $tone', () {
        final verdict = _evaluate(
          _with(_clean(), [_failed(SecurityCheckKind.encryption)]),
          info: _info(tier: tier),
        );

        expect(verdict.reasons.single.tone, tone);
      });
    }

    group('HTTPS downgrade', () {
      List<SecurityCheck> withDowngrade(SecurityCheck check) =>
          [..._clean(), check];

      test('a finding is a caution, with its own reason', () {
        final verdict = _evaluate(withDowngrade(
            _failed(SecurityCheckKind.httpsDowngrade,
                severity: FindingSeverity.warning)));

        expect(verdict.level, VerdictLevel.caution);
        expect(_codes(verdict), [VerdictReasonCode.httpsDowngrade]);
        expect(verdict.severityFor(SecurityCheckKind.httpsDowngrade),
            FindingSeverity.warning);
      });

      test('a finding with no severity is still only a warning', () {
        final verdict = _evaluate(
            withDowngrade(_failed(SecurityCheckKind.httpsDowngrade)));

        expect(verdict.level, VerdictLevel.caution);
      });

      test('a pass, or a check that could not run, changes nothing', () {
        final clean = _evaluate(_clean());
        for (final check in [
          _passed(SecurityCheckKind.httpsDowngrade),
          _unavailable(
              SecurityCheckKind.httpsDowngrade, UnavailableCause.network),
          _unavailable(
              SecurityCheckKind.httpsDowngrade, UnavailableCause.notOverWifi),
        ]) {
          final verdict = _evaluate(withDowngrade(check));
          expect(verdict.level, clean.level, reason: '${check.status}');
          expect(_codes(verdict), _codes(clean), reason: '${check.status}');
        }
      });

      test('behind a sign-in page it is not held against the network', () {
        final verdict = _evaluate(_with(withDowngrade(
          _failed(SecurityCheckKind.httpsDowngrade,
              severity: FindingSeverity.warning),
        ), [
          _failed(SecurityCheckKind.captivePortal,
              severity: FindingSeverity.warning),
        ]));

        expect(_codes(verdict),
            isNot(contains(VerdictReasonCode.httpsDowngrade)));
      });

      test('off the Wi-Fi it is not held against the network', () {
        for (final path in [ProbePath.vpn, ProbePath.otherNetwork]) {
          final verdict = _evaluate(
            withDowngrade(_failed(SecurityCheckKind.httpsDowngrade,
                severity: FindingSeverity.warning)),
            info: _info(probePath: path),
          );

          expect(_codes(verdict),
              isNot(contains(VerdictReasonCode.httpsDowngrade)),
              reason: path.name);
        }
      });
    });

    test('an intercepted certificate', () {
      final verdict = _evaluate(_with(_clean(), [
        _failed(SecurityCheckKind.tls, severity: FindingSeverity.critical)
      ]));

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict), [VerdictReasonCode.tlsIntercepted]);
    });

    test('DNS answers redirected to another address', () {
      final verdict = _evaluate(_with(_clean(), [
        _failed(SecurityCheckKind.dns, severity: FindingSeverity.critical)
      ]));

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict), [VerdictReasonCode.dnsRedirected]);
    });

    test('a TLS or DNS failure with no severity is critical', () {
      final verdict = _evaluate(_with(_clean(), [
        _failed(SecurityCheckKind.tls),
        _failed(SecurityCheckKind.dns),
      ]));

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict),
          [VerdictReasonCode.tlsIntercepted, VerdictReasonCode.dnsRedirected]);
    });

    test('an evil twin mixing open and encrypted access points', () {
      final verdict = _evaluate(_with(_clean(), [
        _failed(SecurityCheckKind.evilTwin, severity: FindingSeverity.critical)
      ]));

      expect(verdict.level, VerdictLevel.notSecure);
      expect(
        verdict.reasons,
        [const VerdictReason(VerdictReasonCode.evilTwin, VerdictTone.critical,
            kind: SecurityCheckKind.evilTwin)],
      );
    });

    test('an evil-twin failure with no severity is critical', () {
      final verdict = _evaluate(
          _with(_clean(), [_failed(SecurityCheckKind.evilTwin)]));

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict), [VerdictReasonCode.evilTwin]);
    });

    test('outranks an unmeasured check', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _encryption(WifiSecurityTier.open),
          _unavailable(SecurityCheckKind.dns, UnavailableCause.network),
        ]),
        info: _info(tier: WifiSecurityTier.open),
      );

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict),
          [VerdictReasonCode.openNetwork, VerdictReasonCode.checksBlocked]);
    });
  });

  group('rule 2: a captive portal', () {
    final portal = _failed(SecurityCheckKind.captivePortal,
        severity: FindingSeverity.warning);

    test('alone makes it inconclusive and says why', () {
      final verdict = _evaluate(_with(_clean(), [portal]));

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(
        verdict.reasons,
        [const VerdictReason(VerdictReasonCode.captivePortal,
            VerdictTone.warning, kind: SecurityCheckKind.captivePortal)],
      );
    });

    test('sets aside TLS and DNS failures measured behind it', () {
      final verdict = _evaluate(_with(_clean(), [
        portal,
        _failed(SecurityCheckKind.tls, severity: FindingSeverity.critical),
        _failed(SecurityCheckKind.dns, severity: FindingSeverity.critical),
      ]));

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [VerdictReasonCode.captivePortal]);
    });

    test('does not add a "blocked" line for probes the portal stopped', () {
      final verdict = _evaluate(_with(_clean(), [
        portal,
        _unavailable(SecurityCheckKind.tls, UnavailableCause.network),
        _unavailable(SecurityCheckKind.dns, UnavailableCause.network),
      ]));

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [VerdictReasonCode.captivePortal]);
    });

    test('keeps the encryption reason, which is not read through the portal',
        () {
      final verdict = _evaluate(_with(_clean(), [
        portal,
        _unavailable(SecurityCheckKind.encryption, UnavailableCause.network),
      ]));

      expect(_codes(verdict),
          [VerdictReasonCode.captivePortal, VerdictReasonCode.checksBlocked]);
      expect(_reason(verdict, VerdictReasonCode.checksBlocked).kind,
          SecurityCheckKind.encryption);
    });

    test('is listed even when the network is not secure anyway', () {
      // An open hotspot behind a sign-in page: the radio, not the portal,
      // says it is open, so that stays critical.
      final verdict = _evaluate(
        _with(_clean(), [portal, _encryption(WifiSecurityTier.open)]),
        info: _info(tier: WifiSecurityTier.open),
      );

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict),
          [VerdictReasonCode.openNetwork, VerdictReasonCode.captivePortal]);
    });

    test('does not set aside an evil twin, which is read from the radio', () {
      final verdict = _evaluate(_with(_clean(), [
        portal,
        _failed(SecurityCheckKind.evilTwin, severity: FindingSeverity.critical),
      ]));

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict),
          [VerdictReasonCode.evilTwin, VerdictReasonCode.captivePortal]);
    });

    test('with a warning is still inconclusive, not caution', () {
      final verdict = _evaluate(_with(
          _clean(), [portal, _readout(SecurityCheckKind.proxy, true)]));

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict),
          [VerdictReasonCode.proxyInUse, VerdictReasonCode.captivePortal]);
    });
  });

  group('rule 3: an unmeasured required check makes it inconclusive', () {
    for (final (cause, code) in [
      (UnavailableCause.permission, VerdictReasonCode.encryptionNeedsPermission),
      (UnavailableCause.network, VerdictReasonCode.checksBlocked),
      (UnavailableCause.platform, VerdictReasonCode.encryptionUnreadable),
      (UnavailableCause.device, VerdictReasonCode.encryptionUnreadable),
      (null, VerdictReasonCode.encryptionUnreadable),
    ]) {
      test('encryption unavailable for cause $cause -> $code', () {
        final verdict = _evaluate(
          _with(_clean(),
              [_unavailable(SecurityCheckKind.encryption, cause)]),
          info: _info(tier: WifiSecurityTier.unknown),
        );

        expect(verdict.level, VerdictLevel.inconclusive);
        expect(
          verdict.reasons,
          [VerdictReason(code, VerdictTone.unknown,
              kind: SecurityCheckKind.encryption)],
        );
      });
    }

    test('encryption never emitted cannot vouch for the link', () {
      final verdict =
          _evaluate(_without(_clean(), SecurityCheckKind.encryption));

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [VerdictReasonCode.encryptionUnreadable]);
    });

    test('an encryption readout is not a verdict either', () {
      final verdict = _evaluate(_with(
          _clean(), [_readout(SecurityCheckKind.encryption, true)]));

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [VerdictReasonCode.encryptionUnreadable]);
    });

    for (final kind in [
      SecurityCheckKind.tls,
      SecurityCheckKind.dns,
      SecurityCheckKind.captivePortal,
    ]) {
      for (final cause in [
        UnavailableCause.network,
        UnavailableCause.platform,
        UnavailableCause.permission,
        null,
      ]) {
        test('${kind.name} unavailable for cause $cause -> checksBlocked', () {
          final verdict =
              _evaluate(_with(_clean(), [_unavailable(kind, cause)]));

          expect(verdict.level, VerdictLevel.inconclusive);
          expect(
            verdict.reasons,
            [const VerdictReason(
                VerdictReasonCode.checksBlocked, VerdictTone.unknown)],
          );
        });
      }

      test('${kind.name} never emitted -> checksBlocked', () {
        final verdict = _evaluate(_without(_clean(), kind));

        expect(verdict.level, VerdictLevel.inconclusive);
        expect(_codes(verdict), [VerdictReasonCode.checksBlocked]);
      });

      test('a ${kind.name} readout leaves the answer open', () {
        final verdict = _evaluate(_with(_clean(), [_readout(kind, true)]));

        expect(verdict.level, VerdictLevel.inconclusive);
        expect(_codes(verdict), [VerdictReasonCode.checksBlocked]);
      });
    }

    test('several blocked probes give one "blocked" line', () {
      final verdict = _evaluate(_with(_clean(), [
        _unavailable(SecurityCheckKind.tls, UnavailableCause.network),
        _unavailable(SecurityCheckKind.dns, UnavailableCause.network),
        _unavailable(SecurityCheckKind.captivePortal, UnavailableCause.network),
      ]));

      expect(_codes(verdict), [VerdictReasonCode.checksBlocked]);
    });

    test('blocked encryption and blocked probes share one "blocked" line', () {
      final verdict = _evaluate(_with(_clean(), [
        _unavailable(SecurityCheckKind.encryption, UnavailableCause.network),
        _unavailable(SecurityCheckKind.tls, UnavailableCause.network),
      ]));

      expect(_codes(verdict), [VerdictReasonCode.checksBlocked]);
    });

    test('out-of-date certificates get their own line, not "blocked"', () {
      final verdict = _evaluate(_with(_clean(),
          [_unavailable(SecurityCheckKind.tls, UnavailableCause.device)]));

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(
        verdict.reasons,
        [const VerdictReason(VerdictReasonCode.deviceClockWrong,
            VerdictTone.unknown, kind: SecurityCheckKind.tls)],
      );
    });

    test('out-of-date certificates and a blocked probe are both named', () {
      final verdict = _evaluate(_with(_clean(), [
        _unavailable(SecurityCheckKind.tls, UnavailableCause.device),
        _unavailable(SecurityCheckKind.dns, UnavailableCause.network),
      ]));

      expect(_codes(verdict), [
        VerdictReasonCode.deviceClockWrong,
        VerdictReasonCode.checksBlocked,
      ]);
    });

    // A warning plus an unmeasured required check is not "caution": caution
    // would imply nothing worse was ruled out, and the unmeasured check might
    // be the worse thing. The warning stays listed.
    for (final (label, warning, warningCode) in [
      ('a proxy', _readout(SecurityCheckKind.proxy, true),
          VerdictReasonCode.proxyInUse),
      ('a suspicious twin',
          _failed(SecurityCheckKind.evilTwin, severity: FindingSeverity.warning),
          VerdictReasonCode.evilTwinSuspicious),
      ('DNS tampering',
          _failed(SecurityCheckKind.dns, severity: FindingSeverity.warning),
          VerdictReasonCode.dnsTampering),
    ]) {
      test('$label with encryption unreadable is inconclusive', () {
        final verdict = _evaluate(
          _with(_clean(), [
            warning,
            _unavailable(
                SecurityCheckKind.encryption, UnavailableCause.permission),
          ]),
          info: _info(tier: WifiSecurityTier.unknown),
        );

        expect(verdict.level, VerdictLevel.inconclusive);
        expect(_codes(verdict),
            [warningCode, VerdictReasonCode.encryptionNeedsPermission]);
      });
    }

    test('legacy WPA with a blocked probe is inconclusive', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _encryption(WifiSecurityTier.wpa),
          _unavailable(SecurityCheckKind.tls, UnavailableCause.network),
        ]),
        info: _info(tier: WifiSecurityTier.wpa),
      );

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [
        VerdictReasonCode.wpaTkipEncryption,
        VerdictReasonCode.checksBlocked,
      ]);
    });
  });

  group('probes that did not test this Wi-Fi', () {
    // notOverWifi is what the service reports; a network cause there was
    // the route's doing as well, not this Wi-Fi's.
    for (final cause in [
      UnavailableCause.notOverWifi,
      UnavailableCause.network,
    ]) {
      test('over mobile data, cause $cause: checksOffWifi, not checksBlocked',
          () {
        final verdict = _evaluate(
          _with(_clean(), [
            _unavailable(SecurityCheckKind.tls, cause),
            _unavailable(SecurityCheckKind.dns, cause),
            _unavailable(SecurityCheckKind.captivePortal, cause),
          ]),
          info: _info(probePath: ProbePath.otherNetwork),
        );

        expect(verdict.level, VerdictLevel.inconclusive);
        expect(
          verdict.reasons,
          [const VerdictReason(
              VerdictReasonCode.checksOffWifi, VerdictTone.unknown)],
        );
      });
    }

    // The path could not be read, or contradicts the probe: the probe's own
    // report says it did not test this Wi-Fi, which is neither "blocked" nor
    // a clock problem.
    for (final kind in [
      SecurityCheckKind.tls,
      SecurityCheckKind.dns,
      SecurityCheckKind.captivePortal,
    ]) {
      for (final path in <ProbePath?>[null, ProbePath.wifi]) {
        test('${kind.name} not over Wi-Fi on path $path -> checksOffWifi', () {
          final verdict = _evaluate(
            _with(_clean(),
                [_unavailable(kind, UnavailableCause.notOverWifi)]),
            info: _info(probePath: path),
          );

          expect(verdict.level, VerdictLevel.inconclusive);
          expect(
            verdict.reasons,
            [const VerdictReason(
                VerdictReasonCode.checksOffWifi, VerdictTone.unknown)],
          );
        });
      }
    }

    test('over mobile data even passes say nothing about this Wi-Fi', () {
      final verdict = _evaluate(_clean(),
          info: _info(probePath: ProbePath.otherNetwork));

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [VerdictReasonCode.checksOffWifi]);
    });

    // Unlike the VPN path line, this one stays beside a critical finding:
    // its advice removes no protection.
    test('over mobile data an open link is still not secure', () {
      final verdict = _evaluate(
        _with(_clean(), [_encryption(WifiSecurityTier.open)]),
        info: _info(
            tier: WifiSecurityTier.open, probePath: ProbePath.otherNetwork),
      );

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict),
          [VerdictReasonCode.openNetwork, VerdictReasonCode.checksOffWifi]);
    });

    test('an unknown path is not assumed to be mobile data', () {
      final verdict = _evaluate(_clean(), info: _info(probePath: null));

      expect(verdict.level, VerdictLevel.secure);
    });
  });

  group('probes through a VPN', () {
    final vpnOn = _readout(SecurityCheckKind.vpn, true);
    final throughVpn = _info(probePath: ProbePath.vpn);
    const vpnPathLine = VerdictReason(
        VerdictReasonCode.checksThroughVpn, VerdictTone.unknown,
        kind: SecurityCheckKind.vpn);
    const vpnActive = VerdictReason(
        VerdictReasonCode.vpnActive, VerdictTone.positive,
        kind: SecurityCheckKind.vpn);

    /// What the service reports for a scan through the tunnel, with
    /// [overrides] taking the place of the checks of their kinds.
    List<SecurityCheck> tunnelled([List<SecurityCheck> overrides = const []]) =>
        _with(_clean(), [
          ...overrides,
          vpnOn,
          _unavailable(
              SecurityCheckKind.captivePortal, UnavailableCause.notOverWifi),
          _unavailable(SecurityCheckKind.dns, UnavailableCause.notOverWifi),
          _unavailable(SecurityCheckKind.tls, UnavailableCause.notOverWifi),
          _unavailable(SecurityCheckKind.latency, UnavailableCause.notOverWifi),
        ]);

    test('leave it unconfirmed: they tested the tunnel, not this Wi-Fi', () {
      final verdict = _evaluate(tunnelled(), info: throughVpn);

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(verdict.reasons, [vpnPathLine, vpnActive]);
    });

    // Before the fix, a VPN turned this hotel Wi-Fi from Unconfirmed into
    // Secure. Android still reports the Wi-Fi's own portal from its flags.
    test('a sign-in page the system reports stays unconfirmed', () {
      final verdict = _evaluate(
        tunnelled([
          _failed(SecurityCheckKind.captivePortal,
              severity: FindingSeverity.warning),
        ]),
        info: throughVpn,
      );

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [
        VerdictReasonCode.captivePortal,
        VerdictReasonCode.checksThroughVpn,
        VerdictReasonCode.vpnActive,
      ]);
    });

    // An interceptor on the Wi-Fi never sees probes that travel inside a
    // tunnel it cannot open, so passes measured there vouch for nothing.
    test('passes measured through the tunnel are not secure', () {
      final verdict = _evaluate(_with(_clean(), [vpnOn]), info: throughVpn);

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(verdict.reasons, [vpnPathLine, vpnActive]);
    });

    // The path line says to turn the VPN off and scan again. A new scan
    // cannot lift "not secure", so beside a critical finding that advice
    // would only remove the protection.
    test('an open link is not secure, with no line saying to turn the VPN off',
        () {
      final verdict = _evaluate(
        tunnelled([_encryption(WifiSecurityTier.open)]),
        info: _info(tier: WifiSecurityTier.open, probePath: ProbePath.vpn),
      );

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict), [
        VerdictReasonCode.openNetwork,
        VerdictReasonCode.vpnActive,
      ]);
    });

    test('an evil twin is not secure, with no line saying to turn the VPN off',
        () {
      final verdict = _evaluate(
        tunnelled([
          _failed(SecurityCheckKind.evilTwin,
              severity: FindingSeverity.critical),
        ]),
        info: throughVpn,
      );

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict), [
        VerdictReasonCode.evilTwin,
        VerdictReasonCode.vpnActive,
      ]);
    });

    test('a WEP link with a reported sign-in page keeps the portal line but '
        'not the VPN one', () {
      final verdict = _evaluate(
        tunnelled([
          _encryption(WifiSecurityTier.wep),
          _failed(SecurityCheckKind.captivePortal,
              severity: FindingSeverity.warning),
        ]),
        info: _info(tier: WifiSecurityTier.wep, probePath: ProbePath.vpn),
      );

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict), [
        VerdictReasonCode.wepEncryption,
        VerdictReasonCode.captivePortal,
        VerdictReasonCode.vpnActive,
      ]);
    });

    // A warning is not "not secure", so the advice may stand there.
    test('legacy WPA keeps the path line', () {
      final verdict = _evaluate(
        tunnelled([_encryption(WifiSecurityTier.wpa)]),
        info: _info(tier: WifiSecurityTier.wpa, probePath: ProbePath.vpn),
      );

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [
        VerdictReasonCode.wpaTkipEncryption,
        VerdictReasonCode.checksThroughVpn,
        VerdictReasonCode.vpnActive,
      ]);
    });

    test('a probe that did not finish in the tunnel is not called blocked',
        () {
      final verdict = _evaluate(
        tunnelled([
          _unavailable(SecurityCheckKind.tls, UnavailableCause.network),
        ]),
        info: throughVpn,
      );

      expect(verdict.reasons, [vpnPathLine, vpnActive]);
    });

    test('the encryption line, read from the radio, stays', () {
      final verdict = _evaluate(
        tunnelled([
          _unavailable(SecurityCheckKind.encryption, UnavailableCause.network),
        ]),
        info: _info(tier: WifiSecurityTier.unknown, probePath: ProbePath.vpn),
      );

      expect(verdict.reasons, [
        const VerdictReason(VerdictReasonCode.checksBlocked,
            VerdictTone.unknown, kind: SecurityCheckKind.encryption),
        vpnPathLine,
        vpnActive,
      ]);
    });

    // The path says where the probes went; the VPN readout only decides
    // whether the traffic-protected line is earned.
    for (final present in [false, null]) {
      test('on the VPN path with the VPN readout $present: path line, '
          'no vpnActive', () {
        final verdict = _evaluate(
          tunnelled([_readout(SecurityCheckKind.vpn, present)]),
          info: throughVpn,
        );

        expect(verdict.level, VerdictLevel.inconclusive);
        expect(verdict.reasons, [vpnPathLine]);
      });
    }
  });

  // The routing step reports these probes as not over Wi-Fi, but the
  // verdict must not depend on it: a failure measured through a VPN or over
  // another network describes that path, and the path line explains it.
  group('path-check failures measured off this Wi-Fi', () {
    for (final (path, pathLine) in [
      (ProbePath.vpn, VerdictReasonCode.checksThroughVpn),
      (ProbePath.otherNetwork, VerdictReasonCode.checksOffWifi),
    ]) {
      for (final (label, failure) in [
        ('a rejected certificate',
            _failed(SecurityCheckKind.tls, severity: FindingSeverity.critical)),
        ('a warning-level certificate failure',
            _failed(SecurityCheckKind.tls, severity: FindingSeverity.warning)),
        ('a certificate failure with no severity',
            _failed(SecurityCheckKind.tls)),
        ('redirected DNS answers',
            _failed(SecurityCheckKind.dns, severity: FindingSeverity.critical)),
        ('altered DNS answers',
            _failed(SecurityCheckKind.dns, severity: FindingSeverity.warning)),
      ]) {
        test('$label over the $path path is not blamed on this Wi-Fi: '
            'unconfirmed, with the path line', () {
          final verdict = _evaluate(_with(_clean(), [failure]),
              info: _info(probePath: path));

          expect(verdict.level, VerdictLevel.inconclusive);
          expect(_codes(verdict), [pathLine]);
        });
      }

      // On those paths a portal result comes from the system's own flags
      // for the Wi-Fi, so it still counts.
      test('a sign-in page reported over the $path path is kept', () {
        final verdict = _evaluate(
          _with(_clean(), [
            _failed(SecurityCheckKind.captivePortal,
                severity: FindingSeverity.warning),
          ]),
          info: _info(probePath: path),
        );

        expect(verdict.level, VerdictLevel.inconclusive);
        expect(_codes(verdict), [VerdictReasonCode.captivePortal, pathLine]);
      });
    }

    test('beside an open link only the radio\'s finding counts', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _encryption(WifiSecurityTier.open),
          _failed(SecurityCheckKind.tls, severity: FindingSeverity.critical),
          _failed(SecurityCheckKind.dns, severity: FindingSeverity.critical),
        ]),
        info: _info(
            tier: WifiSecurityTier.open, probePath: ProbePath.otherNetwork),
      );

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict),
          [VerdictReasonCode.openNetwork, VerdictReasonCode.checksOffWifi]);
    });

    // Measured on this Wi-Fi, or with the path unknown, they still count.
    for (final path in <ProbePath?>[ProbePath.wifi, null]) {
      test('a rejected certificate on path $path is still not secure', () {
        final verdict = _evaluate(
          _with(_clean(), [
            _failed(SecurityCheckKind.tls, severity: FindingSeverity.critical)
          ]),
          info: _info(probePath: path),
        );

        expect(verdict.level, VerdictLevel.notSecure);
        expect(_codes(verdict), [VerdictReasonCode.tlsIntercepted]);
      });
    }
  });

  // A full-tunnel VPN may have carried the probes. A scan where everything
  // passed is covered in "rule 5 and context".
  group('a VPN with the route unread', () {
    final vpnOn = _readout(SecurityCheckKind.vpn, true);
    final unread = _info(probePath: null);

    test('keeps a warning and stays unconfirmed, not caution', () {
      final verdict = _evaluate(
        _with(_clean(), [
          vpnOn,
          _failed(SecurityCheckKind.dns, severity: FindingSeverity.warning),
        ]),
        info: unread,
      );

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [
        VerdictReasonCode.dnsTampering,
        VerdictReasonCode.checksMayUseVpn,
        VerdictReasonCode.vpnActive,
      ]);
    });

    // Its advice is to turn the VPN off and scan again.
    for (final (label, checks, tier) in [
      ('an open link', [_encryption(WifiSecurityTier.open)],
          WifiSecurityTier.open),
      ('an evil twin',
          [_failed(SecurityCheckKind.evilTwin,
              severity: FindingSeverity.critical)],
          WifiSecurityTier.wpa3),
    ]) {
      test('beside $label: not secure, with no line saying to turn the VPN '
          'off', () {
        final verdict = _evaluate(
          _with(_clean(), [vpnOn, ...checks]),
          info: _info(tier: tier, probePath: null),
        );

        expect(verdict.level, VerdictLevel.notSecure);
        expect(verdict.has(VerdictReasonCode.checksMayUseVpn), false);
        expect(verdict.has(VerdictReasonCode.vpnActive), true);
      });
    }

    // A rejected certificate on an unknown path still counts, and the line
    // that would say to turn the VPN off goes with it.
    test('beside a rejected certificate: not secure, no maybe line', () {
      final verdict = _evaluate(
        _with(_clean(), [
          vpnOn,
          _failed(SecurityCheckKind.tls, severity: FindingSeverity.critical),
        ]),
        info: unread,
      );

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict), [
        VerdictReasonCode.tlsIntercepted,
        VerdictReasonCode.vpnActive,
      ]);
    });

    // A known path says where the probes went, so there is nothing to
    // hedge: the Wi-Fi path counts the passes, the VPN path has its own line.
    for (final (path, expected) in [
      (ProbePath.wifi, [VerdictReasonCode.vpnActive]),
      (ProbePath.vpn,
          [VerdictReasonCode.checksThroughVpn, VerdictReasonCode.vpnActive]),
      (ProbePath.otherNetwork,
          [VerdictReasonCode.checksOffWifi, VerdictReasonCode.vpnActive]),
    ]) {
      test('on the $path path: no maybe line', () {
        final verdict =
            _evaluate(_with(_clean(), [vpnOn]), info: _info(probePath: path));

        expect(_codes(verdict), expected);
      });
    }
  });

  group('out-of-date certificates', () {
    // Only the certificate check reads dates. A DNS or portal probe stopped
    // by this device is not a clock problem.
    for (final kind in [
      SecurityCheckKind.dns,
      SecurityCheckKind.captivePortal,
    ]) {
      test('a ${kind.name} check stopped by this device -> checksBlocked, '
          'not deviceClockWrong', () {
        final verdict = _evaluate(
            _with(_clean(), [_unavailable(kind, UnavailableCause.device)]));

        expect(verdict.level, VerdictLevel.inconclusive);
        expect(_codes(verdict), [VerdictReasonCode.checksBlocked]);
      });
    }

    // A portal can serve an expired certificate of its own.
    test('behind a sign-in page are left to the portal line', () {
      final verdict = _evaluate(_with(_clean(), [
        _failed(SecurityCheckKind.captivePortal,
            severity: FindingSeverity.warning),
        _unavailable(SecurityCheckKind.tls, UnavailableCause.device),
      ]));

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [VerdictReasonCode.captivePortal]);
    });

    for (final (path, code) in [
      (ProbePath.vpn, VerdictReasonCode.checksThroughVpn),
      (ProbePath.otherNetwork, VerdictReasonCode.checksOffWifi),
    ]) {
      test('seen over the $path path are left to the path line', () {
        final verdict = _evaluate(
          _with(_clean(),
              [_unavailable(SecurityCheckKind.tls, UnavailableCause.device)]),
          info: _info(probePath: path),
        );

        expect(verdict.level, VerdictLevel.inconclusive);
        expect(_codes(verdict), [code]);
      });
    }

    test('on an unknown path are still named', () {
      final verdict = _evaluate(
        _with(_clean(),
            [_unavailable(SecurityCheckKind.tls, UnavailableCause.device)]),
        info: _info(probePath: null),
      );

      expect(_codes(verdict), [VerdictReasonCode.deviceClockWrong]);
    });
  });

  group('strict Private DNS', () {
    final reachedProvider =
        _unavailable(SecurityCheckKind.dns, UnavailableCause.device);
    const untested = VerdictReason(
        VerdictReasonCode.dnsThroughPrivateDns, VerdictTone.unknown,
        kind: SecurityCheckKind.dns);

    // Not a clock problem, not "blocked", and no "encrypted to this
    // network" line: this network's DNS server was never asked.
    test('says this network\'s DNS was not tested, and nothing else', () {
      final verdict = _evaluate(_with(_clean(), [reachedProvider]),
          info: _strictPrivateDns());

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(verdict.reasons, [untested]);
    });

    test('on an unknown path still says so', () {
      final verdict = _evaluate(_with(_clean(), [reachedProvider]),
          info: _strictPrivateDns(probePath: null));

      expect(verdict.reasons, [untested]);
    });

    test('a probe that got no answers is still blocked', () {
      final verdict = _evaluate(
        _with(_clean(),
            [_unavailable(SecurityCheckKind.dns, UnavailableCause.network)]),
        info: _strictPrivateDns(),
      );

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [VerdictReasonCode.checksBlocked]);
    });

    for (final (path, code) in [
      (ProbePath.vpn, VerdictReasonCode.checksThroughVpn),
      (ProbePath.otherNetwork, VerdictReasonCode.checksOffWifi),
    ]) {
      test('over the $path path the path line explains it', () {
        final verdict = _evaluate(_with(_clean(), [reachedProvider]),
            info: _strictPrivateDns(probePath: path));

        expect(_codes(verdict), [code]);
      });
    }

    // Its advice is to turn Private DNS off and scan again. A new scan
    // cannot lift "not secure", so there that advice would only remove the
    // protection.
    for (final (label, checks, tier) in [
      ('an open link', [_encryption(WifiSecurityTier.open)],
          WifiSecurityTier.open),
      ('an evil twin',
          [_failed(SecurityCheckKind.evilTwin,
              severity: FindingSeverity.critical)],
          WifiSecurityTier.wpa3),
    ]) {
      test('beside $label: not secure, with no line saying to turn Private '
          'DNS off', () {
        final verdict = _evaluate(
          _with(_clean(), [reachedProvider, ...checks]),
          info: WifiInfo(
            securityTier: tier,
            probePath: ProbePath.wifi,
            privateDnsActive: true,
            privateDnsServer: 'dns.example',
          ),
        );

        expect(verdict.level, VerdictLevel.notSecure);
        expect(verdict.reasons.single.tone, VerdictTone.critical);
        expect(verdict.has(VerdictReasonCode.dnsThroughPrivateDns), false);
      });
    }

    // Signing in does not change it, so it is worth saying now.
    test('behind a sign-in page is still named', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _failed(SecurityCheckKind.captivePortal,
              severity: FindingSeverity.warning),
          reachedProvider,
        ]),
        info: _strictPrivateDns(),
      );

      expect(_codes(verdict), [
        VerdictReasonCode.captivePortal,
        VerdictReasonCode.dnsThroughPrivateDns,
      ]);
    });
  });

  group('rule 4: a warning makes it caution', () {
    for (final (label, tier, checks, code) in [
      ('legacy WPA', WifiSecurityTier.wpa,
          [_encryption(WifiSecurityTier.wpa)],
          VerdictReasonCode.wpaTkipEncryption),
      ('Enhanced Open', WifiSecurityTier.owe,
          [_encryption(WifiSecurityTier.owe)], VerdictReasonCode.enhancedOpen),
      ('DNS tampering', WifiSecurityTier.wpa3,
          [_failed(SecurityCheckKind.dns, severity: FindingSeverity.warning)],
          VerdictReasonCode.dnsTampering),
      ('a suspicious twin', WifiSecurityTier.wpa3,
          [_failed(SecurityCheckKind.evilTwin,
              severity: FindingSeverity.warning)],
          VerdictReasonCode.evilTwinSuspicious),
      ('a proxy in use', WifiSecurityTier.wpa3,
          [_readout(SecurityCheckKind.proxy, true)],
          VerdictReasonCode.proxyInUse),
      ('a warning-level certificate failure', WifiSecurityTier.wpa3,
          [_failed(SecurityCheckKind.tls, severity: FindingSeverity.warning)],
          VerdictReasonCode.tlsIntercepted),
    ]) {
      test('$label -> $code', () {
        final verdict =
            _evaluate(_with(_clean(), checks), info: _info(tier: tier));

        expect(verdict.level, VerdictLevel.caution);
        expect(_codes(verdict), [code]);
        expect(verdict.reasons.single.tone, VerdictTone.warning);
      });
    }

    test('Enhanced Open is a warning about the encryption check', () {
      final verdict = _onTier(WifiSecurityTier.owe);

      expect(
        verdict.reasons,
        [const VerdictReason(VerdictReasonCode.enhancedOpen,
            VerdictTone.warning, kind: SecurityCheckKind.encryption)],
      );
    });

    test('a proxy is a warning about the proxy check', () {
      final verdict = _evaluate(
          _with(_clean(), [_readout(SecurityCheckKind.proxy, true)]));

      expect(
        verdict.reasons,
        [const VerdictReason(VerdictReasonCode.proxyInUse,
            VerdictTone.warning, kind: SecurityCheckKind.proxy)],
      );
    });

    test('a confirmed absence of a proxy is no warning', () {
      final verdict = _evaluate(
          _with(_clean(), [_readout(SecurityCheckKind.proxy, false)]));

      expect(verdict.level, VerdictLevel.secure);
    });
  });

  group('rule 5 and context', () {
    test('a personal network is secure, with the version named as unknown',
        () {
      final verdict = _onTier(WifiSecurityTier.personal);

      expect(verdict.level, VerdictLevel.secure);
      expect(
        verdict.reasons,
        [const VerdictReason(VerdictReasonCode.personalVersionUndisclosed,
            VerdictTone.info, kind: SecurityCheckKind.encryption)],
      );
    });

    test('an 802.1X link with no version reported gets the enterprise line, '
        'not the password one', () {
      final verdict = _evaluate(
        _with(_clean(),
            [_passed(SecurityCheckKind.encryption, ungraded: true)]),
        info: _info(tier: WifiSecurityTier.enterprise),
      );

      expect(verdict.level, VerdictLevel.secure);
      expect(
        verdict.reasons,
        [const VerdictReason(VerdictReasonCode.enterpriseVersionUndisclosed,
            VerdictTone.info, kind: SecurityCheckKind.encryption)],
      );
    });

    for (final tier in [
      WifiSecurityTier.wpa2,
      WifiSecurityTier.wpa2wpa3,
      WifiSecurityTier.wpa3,
      WifiSecurityTier.wapi,
      WifiSecurityTier.enterprise,
      WifiSecurityTier.enterprise192,
    ]) {
      test('$tier with everything else clean is secure', () {
        final verdict = _onTier(tier);

        expect(verdict.level, VerdictLevel.secure);
        expect(verdict.reasons, isEmpty);
      });
    }

    test('a VPN with the probes bound to the Wi-Fi adds context without '
        'changing the level', () {
      final verdict = _evaluate(
          _with(_clean(), [_readout(SecurityCheckKind.vpn, true)]));

      expect(verdict.level, VerdictLevel.secure);
      expect(
        verdict.reasons,
        [const VerdictReason(VerdictReasonCode.vpnActive,
            VerdictTone.positive, kind: SecurityCheckKind.vpn)],
      );
    });

    // Bound to the Wi-Fi, the probes tested it, so their passes count. With
    // the path unknown they count too, unless a VPN was on to carry them.
    for (final (label, vpn, path) in [
      ('no VPN, probes bound to the Wi-Fi', false, ProbePath.wifi),
      ('a VPN, probes bound to the Wi-Fi', true, ProbePath.wifi),
      ('no VPN, path unknown', false, null),
    ]) {
      test('$label: secure, no path line', () {
        final verdict = _evaluate(
          _with(_clean(), [_readout(SecurityCheckKind.vpn, vpn)]),
          info: _info(probePath: path),
        );

        expect(verdict.has(VerdictReasonCode.checksThroughVpn), false);
        expect(verdict.has(VerdictReasonCode.checksMayUseVpn), false);
        expect(verdict.has(VerdictReasonCode.vpnActive), vpn == true);
        expect(verdict.level, VerdictLevel.secure);
      });
    }

    // iOS leaves the route unread when its path monitor does not answer in
    // time, or when it prefers an interface it does not name; a full-tunnel
    // VPN may then have carried the probes, so their passes may describe its
    // path.
    test('a VPN, path unknown: unconfirmed, the checks may have gone through '
        'the VPN', () {
      final verdict = _evaluate(
        _with(_clean(), [_readout(SecurityCheckKind.vpn, true)]),
        info: _info(probePath: null),
      );

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(verdict.reasons, const [
        VerdictReason(VerdictReasonCode.checksMayUseVpn, VerdictTone.unknown,
            kind: SecurityCheckKind.vpn),
        VerdictReason(VerdictReasonCode.vpnActive, VerdictTone.positive,
            kind: SecurityCheckKind.vpn),
      ]);
    });

    // The positive line is for automatic mode, where lookups still go to
    // this network's DNS server, encrypted. A blank server name is no
    // server named. Strict mode is covered in its own group.
    for (final (privateDns, server, expected) in [
      (true, null, true),
      (true, '', true),
      (true, '  ', true),
      (false, null, false),
      (null, null, false),
    ]) {
      test('Private DNS $privateDns, server "$server" -> privateDns reason: '
          '$expected', () {
        final verdict = _evaluate(_clean(),
            info: _info(
                privateDnsActive: privateDns, privateDnsServer: server));

        expect(verdict.level, VerdictLevel.secure);
        expect(verdict.has(VerdictReasonCode.privateDns), expected);
        if (expected) {
          expect(_reason(verdict, VerdictReasonCode.privateDns),
              const VerdictReason(VerdictReasonCode.privateDns,
                  VerdictTone.positive, kind: SecurityCheckKind.dns));
        }
      });
    }

    for (final (wps, expected) in [(true, true), (false, false), (null, false)]) {
      test('WPS advertised $wps -> wpsAdvertised reason: $expected', () {
        final verdict = _evaluate(_clean(), info: _info(wpsAdvertised: wps));

        expect(verdict.level, VerdictLevel.secure);
        expect(verdict.has(VerdictReasonCode.wpsAdvertised), expected);
        if (expected) {
          expect(_reason(verdict, VerdictReasonCode.wpsAdvertised),
              const VerdictReason(VerdictReasonCode.wpsAdvertised,
                  VerdictTone.info, kind: SecurityCheckKind.encryption));
        }
      });
    }
  });

  group('reason ordering', () {
    test('critical, then warnings, then unknowns, then context', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _encryption(WifiSecurityTier.open),
          _failed(SecurityCheckKind.evilTwin, severity: FindingSeverity.warning),
          _readout(SecurityCheckKind.proxy, true),
          _unavailable(SecurityCheckKind.tls, UnavailableCause.device),
          _unavailable(SecurityCheckKind.dns, UnavailableCause.network),
          _readout(SecurityCheckKind.vpn, true),
        ]),
        info: _info(
          tier: WifiSecurityTier.open,
          privateDnsActive: true,
          wpsAdvertised: true,
        ),
      );

      expect(verdict.level, VerdictLevel.notSecure);
      expect(_codes(verdict), [
        VerdictReasonCode.openNetwork,
        VerdictReasonCode.evilTwinSuspicious,
        VerdictReasonCode.proxyInUse,
        VerdictReasonCode.deviceClockWrong,
        VerdictReasonCode.checksBlocked,
        VerdictReasonCode.vpnActive,
        VerdictReasonCode.privateDns,
        VerdictReasonCode.wpsAdvertised,
      ]);
    });

    test('the unknowns run certificates, Private DNS, then blocked', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _unavailable(SecurityCheckKind.tls, UnavailableCause.device),
          _unavailable(SecurityCheckKind.dns, UnavailableCause.device),
          _unavailable(SecurityCheckKind.captivePortal, UnavailableCause.network),
        ]),
        info: _strictPrivateDns(),
      );

      expect(_codes(verdict), [
        VerdictReasonCode.deviceClockWrong,
        VerdictReasonCode.dnsThroughPrivateDns,
        VerdictReasonCode.checksBlocked,
      ]);
    });

    test('with the route unread and a VPN on, the unknowns run encryption, '
        'certificates, Private DNS, off this Wi-Fi, then maybe through the '
        'VPN', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _unavailable(
              SecurityCheckKind.encryption, UnavailableCause.permission),
          _unavailable(SecurityCheckKind.tls, UnavailableCause.device),
          _unavailable(SecurityCheckKind.dns, UnavailableCause.device),
          _unavailable(
              SecurityCheckKind.captivePortal, UnavailableCause.notOverWifi),
          _readout(SecurityCheckKind.vpn, true),
        ]),
        info: WifiInfo(
          securityTier: WifiSecurityTier.unknown,
          privateDnsActive: true,
          privateDnsServer: 'dns.example',
        ),
      );

      expect(_codes(verdict), [
        VerdictReasonCode.encryptionNeedsPermission,
        VerdictReasonCode.deviceClockWrong,
        VerdictReasonCode.dnsThroughPrivateDns,
        VerdictReasonCode.checksOffWifi,
        VerdictReasonCode.checksMayUseVpn,
        VerdictReasonCode.vpnActive,
      ]);
    });

    test('maybe through the VPN comes before blocked', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _unavailable(SecurityCheckKind.tls, UnavailableCause.device),
          _unavailable(SecurityCheckKind.dns, UnavailableCause.device),
          _unavailable(SecurityCheckKind.captivePortal, UnavailableCause.network),
          _readout(SecurityCheckKind.vpn, true),
        ]),
        info: _strictPrivateDns(probePath: null),
      );

      expect(_codes(verdict), [
        VerdictReasonCode.deviceClockWrong,
        VerdictReasonCode.dnsThroughPrivateDns,
        VerdictReasonCode.checksMayUseVpn,
        VerdictReasonCode.checksBlocked,
        VerdictReasonCode.vpnActive,
      ]);
    });

    test('the portal leads maybe through the VPN', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _failed(SecurityCheckKind.captivePortal,
              severity: FindingSeverity.warning),
          _readout(SecurityCheckKind.vpn, true),
        ]),
        info: _info(probePath: null),
      );

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(_codes(verdict), [
        VerdictReasonCode.captivePortal,
        VerdictReasonCode.checksMayUseVpn,
        VerdictReasonCode.vpnActive,
      ]);
    });

    test('the portal leads the unknowns', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _failed(SecurityCheckKind.captivePortal,
              severity: FindingSeverity.warning),
          _unavailable(
              SecurityCheckKind.encryption, UnavailableCause.permission),
        ]),
        info: _info(tier: WifiSecurityTier.unknown),
      );

      expect(_codes(verdict), [
        VerdictReasonCode.captivePortal,
        VerdictReasonCode.encryptionNeedsPermission,
      ]);
    });

    test('the VPN path line is an unknown; the VPN leads the context, ahead '
        'of an undisclosed version', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _encryption(WifiSecurityTier.personal),
          _readout(SecurityCheckKind.vpn, true),
        ]),
        info: _info(
          tier: WifiSecurityTier.personal,
          probePath: ProbePath.vpn,
          privateDnsActive: true,
          wpsAdvertised: true,
        ),
      );

      expect(_codes(verdict), [
        VerdictReasonCode.checksThroughVpn,
        VerdictReasonCode.vpnActive,
        VerdictReasonCode.personalVersionUndisclosed,
        VerdictReasonCode.privateDns,
        VerdictReasonCode.wpsAdvertised,
      ]);
    });

    test('each group carries its own tone', () {
      final verdict = _evaluate(
        _with(_clean(), [
          _encryption(WifiSecurityTier.wep),
          _readout(SecurityCheckKind.proxy, true),
          _unavailable(SecurityCheckKind.dns, UnavailableCause.network),
          _readout(SecurityCheckKind.vpn, true),
        ]),
        info: _info(tier: WifiSecurityTier.wep),
      );

      expect(verdict.reasons.map((r) => r.tone), [
        VerdictTone.critical,
        VerdictTone.warning,
        VerdictTone.unknown,
        VerdictTone.positive,
      ]);
    });
  });

  group('mitigatedByVpn', () {
    final vpnOn = _readout(SecurityCheckKind.vpn, true);

    for (final (label, checks, tier, expected) in [
      ('not secure with a VPN', [_encryption(WifiSecurityTier.open), vpnOn],
          WifiSecurityTier.open, true),
      ('caution with a VPN', [_encryption(WifiSecurityTier.wpa), vpnOn],
          WifiSecurityTier.wpa, true),
      ('secure with a VPN', [vpnOn], WifiSecurityTier.wpa3, false),
      ('inconclusive with a VPN',
          [vpnOn, _unavailable(SecurityCheckKind.tls, UnavailableCause.network)],
          WifiSecurityTier.wpa3, false),
      ('not secure without a VPN', [_encryption(WifiSecurityTier.open)],
          WifiSecurityTier.open, false),
    ]) {
      test('$label -> $expected', () {
        final verdict =
            _evaluate(_with(_clean(), checks), info: _info(tier: tier));

        expect(verdict.mitigatedByVpn, expected);
      });
    }
  });

  group('severityFor and toneOf', () {
    for (final (label, checks, info) in [
      ('a clock line, a VPN, Private DNS and WPS',
          [
            _unavailable(SecurityCheckKind.tls, UnavailableCause.device),
            _readout(SecurityCheckKind.vpn, true),
          ],
          _info(privateDnsActive: true, wpsAdvertised: true)),
      ('the VPN path line',
          [_readout(SecurityCheckKind.vpn, true)],
          _info(probePath: ProbePath.vpn)),
      ('the maybe-through-the-VPN line',
          [_readout(SecurityCheckKind.vpn, true)],
          _info(probePath: null)),
      ('the strict Private DNS line',
          [_unavailable(SecurityCheckKind.dns, UnavailableCause.device)],
          _strictPrivateDns()),
    ]) {
      test('severityFor ignores unknowns and context: $label', () {
        final verdict = _evaluate(_with(_clean(), checks), info: info);

        expect(verdict.reasons, isNotEmpty);
        for (final kind in SecurityCheckKind.values) {
          expect(verdict.severityFor(kind), isNull, reason: kind.name);
        }
      });
    }

    test('severityFor reports the worst finding for a kind', () {
      final verdict = SecurityVerdict(
        level: VerdictLevel.notSecure,
        reasons: const [
          VerdictReason(VerdictReasonCode.dnsTampering, VerdictTone.warning,
              kind: SecurityCheckKind.dns),
          VerdictReason(VerdictReasonCode.dnsRedirected, VerdictTone.critical,
              kind: SecurityCheckKind.dns),
        ],
      );

      expect(verdict.severityFor(SecurityCheckKind.dns),
          FindingSeverity.critical);
      expect(verdict.severityFor(SecurityCheckKind.tls), isNull);
    });

    // The verdict sets it aside, as it does a failure behind a sign-in page,
    // so the card must not draw it like an intercepted certificate.
    for (final path in [ProbePath.vpn, ProbePath.otherNetwork]) {
      test('toneOf: a certificate failure measured over the $path path is a '
          'caution, not critical', () {
        final failure =
            _failed(SecurityCheckKind.tls, severity: FindingSeverity.critical);
        final verdict = _evaluate(_with(_clean(), [failure]),
            info: _info(probePath: path));

        expect(verdict.severityFor(SecurityCheckKind.tls), isNull);
        expect(verdict.toneOf(failure), CheckTone.caution);
      });
    }

    final portal = _failed(SecurityCheckKind.captivePortal,
        severity: FindingSeverity.warning);

    for (final (label, checks, tier, probe, expected) in [
      ('a full pass', <SecurityCheck>[], WifiSecurityTier.wpa3,
          _passed(SecurityCheckKind.dns), CheckTone.good),
      ('a WPA2 pass the verdict holds nothing against',
          [_encryption(WifiSecurityTier.wpa2)], WifiSecurityTier.wpa2,
          _encryption(WifiSecurityTier.wpa2), CheckTone.partial),
      ('an Enhanced Open pass the verdict warns about',
          [_encryption(WifiSecurityTier.owe)], WifiSecurityTier.owe,
          _encryption(WifiSecurityTier.owe), CheckTone.caution),
      ('an intercepted certificate',
          [_failed(SecurityCheckKind.tls, severity: FindingSeverity.critical)],
          WifiSecurityTier.wpa3,
          _failed(SecurityCheckKind.tls, severity: FindingSeverity.critical),
          CheckTone.critical),
      ('DNS filtering',
          [_failed(SecurityCheckKind.dns, severity: FindingSeverity.warning)],
          WifiSecurityTier.wpa3,
          _failed(SecurityCheckKind.dns, severity: FindingSeverity.warning),
          CheckTone.caution),
      ('a latency failure, which the verdict ignores',
          [_failed(SecurityCheckKind.latency)], WifiSecurityTier.wpa3,
          _failed(SecurityCheckKind.latency), CheckTone.caution),
      ('a certificate failure behind a sign-in page',
          [portal,
            _failed(SecurityCheckKind.tls, severity: FindingSeverity.critical)],
          WifiSecurityTier.wpa3,
          _failed(SecurityCheckKind.tls, severity: FindingSeverity.critical),
          CheckTone.caution),
      ('the sign-in page itself', [portal], WifiSecurityTier.wpa3, portal,
          CheckTone.caution),
      ('an evil twin with no severity', [_failed(SecurityCheckKind.evilTwin)],
          WifiSecurityTier.wpa3, _failed(SecurityCheckKind.evilTwin),
          CheckTone.critical),
      ('a proxy in use', [_readout(SecurityCheckKind.proxy, true)],
          WifiSecurityTier.wpa3, _readout(SecurityCheckKind.proxy, true),
          CheckTone.caution),
      ('a live VPN', [_readout(SecurityCheckKind.vpn, true)],
          WifiSecurityTier.wpa3, _readout(SecurityCheckKind.vpn, true),
          CheckTone.neutral),
      ('a blocked probe',
          [_unavailable(SecurityCheckKind.dns, UnavailableCause.network)],
          WifiSecurityTier.wpa3,
          _unavailable(SecurityCheckKind.dns, UnavailableCause.network),
          CheckTone.neutral),
      ('a personal pass', [_encryption(WifiSecurityTier.personal)],
          WifiSecurityTier.personal, _encryption(WifiSecurityTier.personal),
          CheckTone.good),
    ]) {
      test('toneOf: $label -> $expected', () {
        final verdict =
            _evaluate(_with(_clean(), checks), info: _info(tier: tier));

        expect(verdict.toneOf(probe), expected);
      });
    }
  });
}
