import 'package:checkmywifi/features/wifi_scan/domain/entities/security_check.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/domain/usecases/calculate_security_score_usecase.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds one check of [kind] with the given status.
SecurityCheck _check(
  SecurityCheckKind kind,
  SecurityCheckStatus status, {
  int? latencyMs,
  UnavailableCause? cause,
  double? credit,
  bool? present,
}) =>
    SecurityCheck(
      kind: kind,
      name: kind.name,
      status: status,
      detail: 'measured',
      cause: cause,
      credit: credit,
      present: present,
      latencyMs: latencyMs,
    );

/// The encryption check as the data source emits it: the graded share of the
/// weight travels on the check, not on a second object that has to agree.
SecurityCheck _encryption(WifiSecurityTier tier) {
  final credit = CalculateSecurityScoreUseCase.encryptionCreditOf(tier);
  if (credit == null) {
    return _check(
      SecurityCheckKind.encryption,
      SecurityCheckStatus.unavailable,
      cause: UnavailableCause.platform,
    );
  }
  // Same weak-tier definition the data source uses.
  final weak = tier == WifiSecurityTier.open ||
      tier == WifiSecurityTier.oweTransition ||
      tier == WifiSecurityTier.wep ||
      tier == WifiSecurityTier.wpa;
  return _check(
    SecurityCheckKind.encryption,
    weak ? SecurityCheckStatus.failed : SecurityCheckStatus.passed,
    credit: credit,
  );
}

/// All seven checks at [status], with the encryption check graded for [tier]
/// and the VPN readout informational, exactly as a real scan produces them.
List<SecurityCheck> _all(
  SecurityCheckStatus status, {
  WifiSecurityTier tier = WifiSecurityTier.wpa3,
}) =>
    SecurityCheckKind.values.map((kind) {
      if (kind == SecurityCheckKind.encryption) return _encryption(tier);
      if (kind == SecurityCheckKind.vpn) {
        return _check(kind, SecurityCheckStatus.informational, present: false);
      }
      return _check(kind, status);
    }).toList(growable: false);

/// Replaces the check of [kind] in [checks].
List<SecurityCheck> _with(
  List<SecurityCheck> checks,
  SecurityCheckKind kind,
  SecurityCheckStatus status, {
  int? latencyMs,
  UnavailableCause? cause,
}) =>
    checks
        .map((c) => c.kind == kind
            ? _check(kind, status, latencyMs: latencyMs, cause: cause)
            : c)
        .toList(growable: false);

void main() {
  late CalculateSecurityScoreUseCase useCase;

  setUp(() {
    useCase = const CalculateSecurityScoreUseCase();
  });

  group('CalculateSecurityScoreUseCase', () {
    test('scores 100 when every check passes on a WPA3 network', () async {
      final result = await useCase(ScoreParams(
        checks: _all(SecurityCheckStatus.passed),
      ));

      result.fold((_) => fail('should not fail'), (score) {
        expect(score.value, 100);
        expect(score.measuredWeight, 100);
        expect(score.unmeasured, isEmpty);
        expect(score.isComplete, true);
      });
    });

    test('an open network loses the whole encryption weight', () async {
      final result = await useCase(ScoreParams(
        checks:
            _all(SecurityCheckStatus.passed, tier: WifiSecurityTier.open),
      ));

      // 100 - 30 points of encryption credit.
      result.fold((_) => fail('should not fail'),
          (score) => expect(score.value, 70));
    });

    test('WEP earns only a tenth of the encryption weight', () async {
      final result = await useCase(ScoreParams(
        checks: _all(SecurityCheckStatus.passed, tier: WifiSecurityTier.wep),
      ));

      // 70 + 30 * 0.10 = 73.
      result.fold((_) => fail('should not fail'),
          (score) => expect(score.value, 73));
    });

    test('WPA2 scores below WPA3 but far above WEP', () async {
      final wpa2 = await useCase(ScoreParams(
        checks: _all(SecurityCheckStatus.passed, tier: WifiSecurityTier.wpa2),
      ));

      // 70 + 30 * 0.85 = 95.5 -> 96.
      wpa2.fold((_) => fail('should not fail'),
          (score) => expect(score.value, 96));
    });

    test('a detected evil twin moves the score', () async {
      final result = await useCase(ScoreParams(
        checks: _with(_all(SecurityCheckStatus.passed),
            SecurityCheckKind.evilTwin, SecurityCheckStatus.failed),
      ));

      result.fold((_) => fail('should not fail'),
          (score) => expect(score.value, 85));
    });

    test('a captive portal moves the score', () async {
      final result = await useCase(ScoreParams(
        checks: _with(_all(SecurityCheckStatus.passed),
            SecurityCheckKind.captivePortal, SecurityCheckStatus.failed),
      ));

      result.fold((_) => fail('should not fail'),
          (score) => expect(score.value, 85));
    });

    test('a DNS deviation moves the score', () async {
      final result = await useCase(ScoreParams(
        checks: _with(_all(SecurityCheckStatus.passed), SecurityCheckKind.dns,
            SecurityCheckStatus.failed),
      ));

      result.fold((_) => fail('should not fail'),
          (score) => expect(score.value, 80));
    });

    test('a rejected certificate moves the score', () async {
      final result = await useCase(ScoreParams(
        checks: _with(_all(SecurityCheckStatus.passed), SecurityCheckKind.tls,
            SecurityCheckStatus.failed),
      ));

      result.fold((_) => fail('should not fail'),
          (score) => expect(score.value, 85));
    });

    test('an unreachable latency probe is penalised, not ignored', () async {
      // latencyMs stays null because nothing completed: the old
      // `latencyMs > 200` gate would have deducted nothing here.
      final result = await useCase(ScoreParams(
        checks: _with(_all(SecurityCheckStatus.passed),
            SecurityCheckKind.latency, SecurityCheckStatus.failed),
      ));

      result.fold((_) => fail('should not fail'),
          (score) => expect(score.value, 95));
    });

    test('the VPN readout never moves the score', () async {
      List<SecurityCheck> withTunnel(bool present) =>
          _all(SecurityCheckStatus.passed)
              .map((c) => c.kind == SecurityCheckKind.vpn
                  ? _check(SecurityCheckKind.vpn,
                      SecurityCheckStatus.informational,
                      present: present)
                  : c)
              .toList(growable: false);

      final tunnelUp =
          await useCase(ScoreParams(checks: withTunnel(true)));
      final tunnelDown =
          await useCase(ScoreParams(checks: withTunnel(false)));

      expect(
        tunnelUp.fold((_) => null, (s) => s.value),
        tunnelDown.fold((_) => null, (s) => s.value),
      );
    });

    test('platform-unavailable checks are excluded from both sides', () async {
      // The iOS shape: no encryption and no evil-twin measurement.
      var checks = _with(_all(SecurityCheckStatus.passed),
          SecurityCheckKind.encryption, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.platform);
      checks = _with(
          checks, SecurityCheckKind.evilTwin, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.platform);

      final result = await useCase(ScoreParams(checks: checks));

      result.fold((_) => fail('should not fail'), (score) {
        expect(score.value, 100, reason: 'everything measurable passed');
        expect(score.measuredWeight, 55);
        expect(score.totalWeight, 100);
        expect(score.isPartial, true);
        expect(score.isInconclusive, false);
        expect(
          score.unmeasured,
          containsAll(
              [SecurityCheckKind.encryption, SecurityCheckKind.evilTwin]),
        );
      });
    });

    test('a permission-unavailable check is excluded, never penalised',
        () async {
      // Android with location refused: the radio-derived checks cannot run,
      // but the five network probes did, so the device scores out of 55.
      var checks = _with(_all(SecurityCheckStatus.passed),
          SecurityCheckKind.encryption, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.permission);
      checks = _with(
          checks, SecurityCheckKind.evilTwin, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.permission);

      final result = await useCase(ScoreParams(checks: checks));

      result.fold((_) => fail('should not fail'), (score) {
        expect(score.value, 100);
        expect(score.measuredWeight, 55);
        expect(score.isInconclusive, false);
      });
    });

    test('a network that blocks probes is penalised, not excluded', () async {
      // A captive portal before sign-in: TLS, DNS and latency all come back
      // unavailable because the network stopped them. Excluding them used to
      // collapse the denominator to 60 and report 'Safe'.
      var checks = _all(SecurityCheckStatus.passed);
      for (final kind in [
        SecurityCheckKind.tls,
        SecurityCheckKind.dns,
        SecurityCheckKind.latency,
      ]) {
        checks = _with(checks, kind, SecurityCheckStatus.unavailable,
            cause: UnavailableCause.network);
      }
      checks = _with(checks, SecurityCheckKind.captivePortal,
          SecurityCheckStatus.failed);

      final result = await useCase(ScoreParams(checks: checks));

      result.fold((_) => fail('should not fail'), (score) {
        // 30 of 100: only the encryption and evil-twin weight was earned.
        expect(score.measuredWeight, 100,
            reason: 'blocked checks keep their weight');
        expect(score.value, 45);
        expect(score.isInconclusive, true);
        expect(
          score.blockedByNetwork,
          containsAll([
            SecurityCheckKind.tls,
            SecurityCheckKind.dns,
            SecurityCheckKind.latency,
          ]),
        );
      });
    });

    test('an ungradeable security tier is excluded, never credited', () async {
      // The capabilities could not be parsed, so the encryption check reports
      // itself unavailable rather than guessing a grade.
      final result = await useCase(ScoreParams(
        checks:
            _all(SecurityCheckStatus.passed, tier: WifiSecurityTier.unknown),
      ));

      result.fold((_) => fail('should not fail'), (score) {
        // Every other check still counted: 100 - the 30 encryption points.
        expect(score.measuredWeight, 70);
        expect(score.unmeasured, contains(SecurityCheckKind.encryption));
      });
    });

    test('a check that was never emitted counts as unmeasured', () async {
      final result = await useCase(ScoreParams(
        checks: [_check(SecurityCheckKind.dns, SecurityCheckStatus.passed)],
      ));

      result.fold((_) => fail('should not fail'), (score) {
        expect(score.value, 100);
        expect(score.measuredWeight, 20);
        expect(score.unmeasured.length, SecurityCheckKind.values.length - 1);
        expect(score.isPartial, true);
      });
    });

    test('nothing measurable yields no score at all', () async {
      final result = await useCase(ScoreParams(
        checks: SecurityCheckKind.values
            .map((kind) => _check(kind, SecurityCheckStatus.unavailable,
                cause: UnavailableCause.platform))
            .toList(growable: false),
      ));

      result.fold((_) => fail('should not fail'), (score) {
        expect(score.value, isNull, reason: 'absence of evidence is not 100');
        expect(score.measuredWeight, 0);
        expect(score.isComplete, false);
        expect(score.isPartial, false);
      });
    });

    test('scores 0 when everything measurable failed on an open network',
        () async {
      final result = await useCase(ScoreParams(
        checks: _all(SecurityCheckStatus.failed, tier: WifiSecurityTier.open),
      ));

      result.fold((_) => fail('should not fail'),
          (score) => expect(score.value, 0));
    });

    test('earnedPointsOf mirrors the arithmetic for a graded pass', () {
      final wpa2 = _encryption(WifiSecurityTier.wpa2);
      expect(CalculateSecurityScoreUseCase.earnedPointsOf(wpa2), 26);

      final owe = _encryption(WifiSecurityTier.owe);
      expect(CalculateSecurityScoreUseCase.earnedPointsOf(owe), 12);

      final dns = _check(SecurityCheckKind.dns, SecurityCheckStatus.passed);
      expect(CalculateSecurityScoreUseCase.earnedPointsOf(dns), 20);

      final blockedTls = _check(
          SecurityCheckKind.tls, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.network);
      expect(CalculateSecurityScoreUseCase.earnedPointsOf(blockedTls), 0);
    });
  });
}
