import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_result.dart';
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
  bool ungraded = false,
  bool? present,
}) =>
    SecurityCheck(
      kind: kind,
      name: kind.name,
      status: status,
      detail: 'measured',
      cause: cause,
      credit: credit,
      ungraded: ungraded,
      present: present,
      latencyMs: latencyMs,
    );

/// The encryption check as the data source emits it: the graded share of the
/// weight travels on the check, not on a second object that has to agree.
///
/// An unknown tier is a check that could not run. A personal tier — iOS's
/// "WPA/WPA2/WPA3 Personal" — is a pass whose grade was not reported, so it
/// is marked ungraded instead of being mistaken for an unavailable check.
SecurityCheck _encryption(WifiSecurityTier tier) {
  if (tier == WifiSecurityTier.personal) {
    return _check(
      SecurityCheckKind.encryption,
      SecurityCheckStatus.passed,
      ungraded: true,
    );
  }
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

/// One check of every kind at [status], with the encryption check graded for
/// [tier] and the VPN and proxy readouts informational, exactly as a real
/// scan produces them.
List<SecurityCheck> _all(
  SecurityCheckStatus status, {
  WifiSecurityTier tier = WifiSecurityTier.wpa3,
}) =>
    SecurityCheckKind.values.map((kind) {
      return switch (kind) {
        SecurityCheckKind.encryption => _encryption(tier),
        SecurityCheckKind.vpn || SecurityCheckKind.proxy =>
          _check(kind, SecurityCheckStatus.informational, present: false),
        _ => _check(kind, status),
      };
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

/// The kinds that carry score weight.
final _weighted = SecurityCheckKind.values
    .where((k) => CalculateSecurityScoreUseCase.weightOf(k) > 0)
    .toList(growable: false);

void main() {
  late CalculateSecurityScoreUseCase useCase;

  setUp(() {
    useCase = const CalculateSecurityScoreUseCase();
  });

  Future<SecurityScore> scoreOf(List<SecurityCheck> checks) async {
    final result = await useCase(ScoreParams(checks: checks));
    return result.fold((_) => fail('should not fail'), (score) => score);
  }

  group('weight table', () {
    test('the weights add up to 100 points', () {
      final total = SecurityCheckKind.values
          .fold(0, (sum, k) => sum + CalculateSecurityScoreUseCase.weightOf(k));
      expect(total, 100);
    });

    test('only the kinds that feed the verdict alone are weightless', () {
      final weightless = SecurityCheckKind.values
          .where((k) => CalculateSecurityScoreUseCase.weightOf(k) == 0)
          .toSet();
      expect(weightless, {
        SecurityCheckKind.vpn,
        SecurityCheckKind.proxy,
        SecurityCheckKind.httpsDowngrade,
      });
    });

    test('a downgrade finding does not move the number', () async {
      final clean = await scoreOf(_all(SecurityCheckStatus.passed));
      final found = await scoreOf(_with(_all(SecurityCheckStatus.passed),
          SecurityCheckKind.httpsDowngrade, SecurityCheckStatus.failed));

      expect(found.value, clean.value);
      expect(found.unmeasured, clean.unmeasured);
    });

    // Every tier, so a new one cannot slip in without a decision.
    const credits = <WifiSecurityTier, double?>{
      WifiSecurityTier.unknown: null,
      WifiSecurityTier.personal: null,
      WifiSecurityTier.open: 0.0,
      WifiSecurityTier.oweTransition: 0.0,
      WifiSecurityTier.wep: 0.10,
      WifiSecurityTier.wpa: 0.30,
      WifiSecurityTier.owe: 0.40,
      WifiSecurityTier.wapi: 0.70,
      WifiSecurityTier.wpa2: 0.85,
      WifiSecurityTier.wpa2wpa3: 0.90,
      WifiSecurityTier.wpa3: 1.0,
      WifiSecurityTier.enterprise: 1.0,
      WifiSecurityTier.enterprise192: 1.0,
    };

    test('the credit table covers every tier', () {
      expect(credits.keys.toSet(), WifiSecurityTier.values.toSet());
    });

    for (final MapEntry(key: tier, value: credit) in credits.entries) {
      test('$tier earns ${credit ?? 'no grade'}', () {
        expect(CalculateSecurityScoreUseCase.encryptionCreditOf(tier), credit);
      });
    }
  });

  group('CalculateSecurityScoreUseCase', () {
    test('scores 100 when every check passes on a WPA3 network', () async {
      final score = await scoreOf(_all(SecurityCheckStatus.passed));

      expect(score.value, 100);
      expect(score.measuredWeight, 100);
      expect(score.unmeasured, isEmpty);
      expect(score.isComplete, true);
    });

    test('an open network loses the whole encryption weight', () async {
      final score = await scoreOf(
          _all(SecurityCheckStatus.passed, tier: WifiSecurityTier.open));

      // 100 - 30 points of encryption credit.
      expect(score.value, 70);
    });

    test('WEP earns only a tenth of the encryption weight', () async {
      final score = await scoreOf(
          _all(SecurityCheckStatus.passed, tier: WifiSecurityTier.wep));

      // 70 + 30 * 0.10 = 73.
      expect(score.value, 73);
    });

    test('WPA2 scores below WPA3 but far above WEP', () async {
      final score = await scoreOf(
          _all(SecurityCheckStatus.passed, tier: WifiSecurityTier.wpa2));

      // 70 + 30 * 0.85 = 95.5 -> 96.
      expect(score.value, 96);
    });

    // Each failure costs exactly its own weight out of 100.
    for (final (kind, expected) in [
      (SecurityCheckKind.evilTwin, 85),
      (SecurityCheckKind.captivePortal, 85),
      (SecurityCheckKind.dns, 80),
      (SecurityCheckKind.tls, 85),
      (SecurityCheckKind.latency, 95),
    ]) {
      test('a failed ${kind.name} check costs its whole weight', () async {
        final score = await scoreOf(_with(
            _all(SecurityCheckStatus.passed), kind, SecurityCheckStatus.failed));

        expect(score.value, expected);
        expect(score.measuredWeight, 100);
      });
    }

    test('the VPN readout never moves the score', () async {
      List<SecurityCheck> withTunnel(bool present) =>
          _all(SecurityCheckStatus.passed)
              .map((c) => c.kind == SecurityCheckKind.vpn
                  ? _check(SecurityCheckKind.vpn,
                      SecurityCheckStatus.informational,
                      present: present)
                  : c)
              .toList(growable: false);

      final tunnelUp = await scoreOf(withTunnel(true));
      final tunnelDown = await scoreOf(withTunnel(false));

      expect(tunnelUp.value, tunnelDown.value);
    });

    test('a proxy in use never moves the score: the verdict cautions on it',
        () async {
      final checks = _all(SecurityCheckStatus.passed)
          .map((c) => c.kind == SecurityCheckKind.proxy
              ? _check(SecurityCheckKind.proxy,
                  SecurityCheckStatus.informational,
                  present: true)
              : c)
          .toList(growable: false);

      final score = await scoreOf(checks);

      expect(score.value, 100);
      expect(score.isComplete, true);
    });

    test('platform-unavailable checks are excluded from both sides', () async {
      // The iOS shape: no encryption and no evil-twin measurement.
      var checks = _with(_all(SecurityCheckStatus.passed),
          SecurityCheckKind.encryption, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.platform);
      checks = _with(
          checks, SecurityCheckKind.evilTwin, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.platform);

      final score = await scoreOf(checks);

      expect(score.value, 100, reason: 'everything measurable passed');
      expect(score.measuredWeight, 55);
      expect(score.totalWeight, 100);
      expect(score.isPartial, true);
      expect(score.isInconclusive, false);
      expect(
        score.unmeasured,
        containsAll([SecurityCheckKind.encryption, SecurityCheckKind.evilTwin]),
      );
    });

    test('a permission-unavailable check is excluded, never penalised',
        () async {
      // Android with location refused: the radio-derived checks cannot run,
      // but the network probes did, so the device scores out of 55.
      var checks = _with(_all(SecurityCheckStatus.passed),
          SecurityCheckKind.encryption, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.permission);
      checks = _with(
          checks, SecurityCheckKind.evilTwin, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.permission);

      final score = await scoreOf(checks);

      expect(score.value, 100);
      expect(score.measuredWeight, 55);
      expect(score.isInconclusive, false);
    });

    test('a wrong device clock is excluded like a platform limit', () async {
      final score = await scoreOf(_with(_all(SecurityCheckStatus.passed),
          SecurityCheckKind.tls, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.device));

      expect(score.value, 100);
      expect(score.measuredWeight, 85);
      expect(score.unmeasured, [SecurityCheckKind.tls]);
      expect(score.blockedByNetwork, isEmpty);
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
      checks = _with(
          checks, SecurityCheckKind.captivePortal, SecurityCheckStatus.failed);

      final score = await scoreOf(checks);

      // 45 of 100: only the encryption (30) and evil-twin (15) weight was
      // earned; the failed portal and the three blocked probes earn nothing.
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

    test('an unavailable check with no cause counts as zero, never excluded',
        () async {
      // The public constructor allows a null cause. Excluding such a check
      // would be the reading most favourable to the network, so it is scored
      // like one the network blocked.
      final score = await scoreOf(_with(_all(SecurityCheckStatus.passed),
          SecurityCheckKind.tls, SecurityCheckStatus.unavailable));

      expect(score.measuredWeight, 100);
      expect(score.value, 85);
      expect(score.blockedByNetwork, [SecurityCheckKind.tls]);
      expect(score.unmeasured, isEmpty);
      expect(score.isInconclusive, true);
    });

    test('an ungradeable security tier is excluded, never credited', () async {
      // The capabilities could not be parsed, so the encryption check reports
      // itself unavailable rather than guessing a grade.
      final score = await scoreOf(
          _all(SecurityCheckStatus.passed, tier: WifiSecurityTier.unknown));

      // Every other check still counted: 100 - the 30 encryption points.
      expect(score.measuredWeight, 70);
      expect(score.unmeasured, contains(SecurityCheckKind.encryption));
    });

    test('a personal pass is listed as ungraded, not as unmeasured', () async {
      // iOS "WPA/WPA2/WPA3 Personal": encrypted, version not reported. The
      // check passes, but no grade is invented for it.
      final score = await scoreOf(
          _all(SecurityCheckStatus.passed, tier: WifiSecurityTier.personal));

      expect(score.value, 100);
      expect(score.measuredWeight, 70);
      expect(score.ungraded, [SecurityCheckKind.encryption]);
      expect(score.unmeasured, isEmpty);
      expect(score.isPartial, false);
      expect(score.isComplete, false);
    });

    test('a check that was never emitted counts as unmeasured', () async {
      final score = await scoreOf(
          [_check(SecurityCheckKind.dns, SecurityCheckStatus.passed)]);

      expect(score.value, 100);
      expect(score.measuredWeight, 20);
      // Every weighted kind but DNS; the weightless VPN and proxy readouts
      // could not have changed the number, so their absence is not named.
      expect(
        score.unmeasured.toSet(),
        (_weighted.toSet()..remove(SecurityCheckKind.dns)),
      );
      expect(score.isPartial, true);
    });

    test('weightless kinds that were never emitted leave the score complete',
        () async {
      final checks = _all(SecurityCheckStatus.passed)
          .where((c) =>
              c.kind != SecurityCheckKind.proxy &&
              c.kind != SecurityCheckKind.vpn)
          .toList(growable: false);

      final score = await scoreOf(checks);

      expect(score.value, 100);
      expect(score.unmeasured, isEmpty);
      expect(score.isPartial, false);
      expect(score.isComplete, true);
    });

    for (final cause in [...UnavailableCause.values, null]) {
      test('a weightless check unavailable for cause $cause changes nothing',
          () async {
        var checks = _with(_all(SecurityCheckStatus.passed),
            SecurityCheckKind.proxy, SecurityCheckStatus.unavailable,
            cause: cause);
        checks = _with(
            checks, SecurityCheckKind.vpn, SecurityCheckStatus.unavailable,
            cause: cause);

        final score = await scoreOf(checks);

        expect(score.value, 100);
        expect(score.unmeasured, isEmpty);
        expect(score.blockedByNetwork, isEmpty);
        expect(score.isComplete, true);
      });
    }

    test('a readout on a weighted kind is named as unmeasured', () async {
      final score = await scoreOf(_with(_all(SecurityCheckStatus.passed),
          SecurityCheckKind.latency, SecurityCheckStatus.informational));

      expect(score.value, 100);
      expect(score.measuredWeight, 95);
      expect(score.unmeasured, [SecurityCheckKind.latency]);
    });

    test('nothing measurable yields no score at all', () async {
      final score = await scoreOf(SecurityCheckKind.values
          .map((kind) => _check(kind, SecurityCheckStatus.unavailable,
              cause: UnavailableCause.platform))
          .toList(growable: false));

      expect(score.value, isNull, reason: 'absence of evidence is not 100');
      expect(score.measuredWeight, 0);
      expect(score.isComplete, false);
      expect(score.isPartial, false);
      expect(score.unmeasured.toSet(), _weighted.toSet());
    });

    test('scores 0 when everything measurable failed on an open network',
        () async {
      final score = await scoreOf(
          _all(SecurityCheckStatus.failed, tier: WifiSecurityTier.open));

      expect(score.value, 0);
    });

    test('earnedPointsOf mirrors the arithmetic for a graded pass', () {
      final wpa2 = _encryption(WifiSecurityTier.wpa2);
      expect(CalculateSecurityScoreUseCase.earnedPointsOf(wpa2), 26);

      final owe = _encryption(WifiSecurityTier.owe);
      expect(CalculateSecurityScoreUseCase.earnedPointsOf(owe), 12);

      final personal = _encryption(WifiSecurityTier.personal);
      expect(CalculateSecurityScoreUseCase.earnedPointsOf(personal), 0);

      final dns = _check(SecurityCheckKind.dns, SecurityCheckStatus.passed);
      expect(CalculateSecurityScoreUseCase.earnedPointsOf(dns), 20);

      final blockedTls = _check(
          SecurityCheckKind.tls, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.network);
      expect(CalculateSecurityScoreUseCase.earnedPointsOf(blockedTls), 0);
    });
  });
}
