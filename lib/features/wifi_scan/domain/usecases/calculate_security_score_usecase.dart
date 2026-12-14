import 'package:dartz/dartz.dart';
import 'package:injectable/injectable.dart';

import '../../../../core/error/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/scan_result.dart';
import '../entities/security_check.dart';
import '../entities/wifi_info.dart';

/// Input parameters for score calculation.
///
/// The checks are the whole input. The grade of a graded check travels on the
/// check itself ([SecurityCheck.credit]), so the scorer no longer re-derives
/// the encryption tier from a second object that had to agree with the first.
class ScoreParams {
  const ScoreParams({required this.checks});

  final List<SecurityCheck> checks;
}

/// Turns the measurements into a score that only reflects what was measured.
///
/// ## How the number is built
///
/// Every check kind carries a weight. A check that returned a verdict adds its
/// weight to `possible`; the share of that weight it earned is added to
/// `earned`. The score is then `round(earned / possible * 100)`.
///
/// What happens to a check that produced no verdict depends on WHY, which the
/// probe records in [SecurityCheck.cause]:
///
/// - [UnavailableCause.platform] and [UnavailableCause.permission] are limits
///   of the device, not evidence about the network. They are excluded from
///   BOTH sides, so an unmeasurable check can neither credit nor penalise.
/// - [UnavailableCause.network] is the network itself blocking the probe. The
///   weight stays in `possible` and earns nothing, and the kind is recorded in
///   [SecurityScore.blockedByNetwork] so the UI prints "Inconclusive" rather
///   than a band. Excluding these was the old "exception reported as a pass"
///   defect moved into the arithmetic: a captive portal that blocked the TLS,
///   DNS and latency probes used to collapse the denominator and score 75.
/// - [UnavailableCause.device] — a wrong device clock, say — is excluded the
///   same way: it describes the phone, not the network.
/// - [UnavailableCause.notOverWifi] — a probe that went through a VPN or over
///   mobile data — is excluded too: it tested another path, and the Wi-Fi
///   neither passed it nor blocked it.
/// - An unavailable check that names no cause at all is scored like one the
///   network blocked: zero, and listed in [SecurityScore.blockedByNetwork].
///   Excluding it would be the reading most favourable to the network, and a
///   reason nobody recorded cannot earn that.
/// - [SecurityCheckStatus.informational] is never scored. On a kind that
///   carries weight it is not a verdict either, so the kind is named in
///   [SecurityScore.unmeasured] instead of dropping out unseen.
/// - A check marked [SecurityCheck.ungraded] measured its verdict but not its
///   grade (iOS "WPA/WPA2/WPA3 Personal"). It is excluded from both sides and
///   listed in [SecurityScore.ungraded], rather than credited with a grade
///   that was never read.
/// - A weightless kind (vpn, proxy) can never move the number, so it can
///   never make the score partial or inconclusive either, whether it ran,
///   could not run, or was never emitted.
///
/// Normalising against the weight that counted — rather than against a fixed
/// base of 100 — is what makes the number mean the same thing on both
/// platforms. On Android every check runs. On iOS Apple forbids access-point
/// scanning, so evil-twin detection is unavailable, and so is encryption
/// wherever the system does not report the connection's security type; the
/// rest are scored out of their own weight (55 when both are missing) instead
/// of a device with less evidence quietly scoring higher than one with more.
/// When nothing at all could be weighed there is no score:
/// [SecurityScore.value] is null, never 100.
///
/// ## Weight table (points of the 100 available when everything is measured)
///
/// | Kind           | Weight | How it is earned                              |
/// |----------------|--------|-----------------------------------------------|
/// | encryption     | 30     | graded by the check's own credit, see below    |
/// | dns            | 20     | all or nothing                                 |
/// | evilTwin       | 15     | all or nothing                                 |
/// | captivePortal  | 15     | all or nothing                                 |
/// | tls            | 15     | all or nothing                                 |
/// | latency        | 5      | all or nothing (any failure costs all 5)       |
/// | vpn            | 0      | informational — see below                      |
/// | proxy          | 0      | informational — it feeds the verdict instead   |
/// | httpsDowngrade | 0      | a finding feeds the verdict instead            |
///
/// The VPN check is deliberately weightless. Not running a VPN is not a
/// vulnerability, so penalising its absence would be another invented verdict;
/// the check is reported to the user and excluded from the arithmetic.
///
/// ## Encryption grading
///
/// The encryption term is graded, not binary, because "secured" spans ciphers
/// that range from unbreakable to broken. [encryptionCreditOf] is the table,
/// and the data source stamps its result onto the encryption check so the
/// report card can print the points actually earned rather than the full
/// weight:
///
/// - WPA3-SAE / WPA2-Enterprise / WPA3-Enterprise / 192-bit: 1.00 (30 pts)
/// - WPA2/WPA3 transition: 0.90 — a PSK-capable attacker can force WPA2
/// - WPA2-PSK: 0.85
/// - WAPI: 0.70
/// - Enhanced Open (OWE): 0.40 — encrypted but unauthenticated
/// - WPA (TKIP), legacy: 0.30
/// - WEP: 0.10 — broken
/// - Open, and OWE transition (legacy clients join unencrypted): 0.00
/// - TKIP still accepted beside a stronger cipher: [tkipPenalty] less, never
///   below WPA's 0.30 — every client must decrypt broadcast frames, so the
///   network protects them with TKIP for its legacy clients
/// - personal (WPA/WPA2/WPA3 Personal, version not disclosed), and an 802.1X
///   link whose WPA version the system did not report: not graded — the
///   check passes, is marked ungraded and is excluded from the ratio
/// - unknown: the check reports itself unavailable instead, so it is excluded
@lazySingleton
class CalculateSecurityScoreUseCase
    implements UseCase<SecurityScore, ScoreParams> {
  const CalculateSecurityScoreUseCase();

  /// Weight per kind. Exhaustive: adding a [SecurityCheckKind] without giving
  /// it a weight here will not compile, so a new check cannot silently fail to
  /// affect the score.
  static int weightOf(SecurityCheckKind kind) => switch (kind) {
        SecurityCheckKind.encryption => 30,
        SecurityCheckKind.dns => 20,
        SecurityCheckKind.evilTwin => 15,
        SecurityCheckKind.captivePortal => 15,
        SecurityCheckKind.tls => 15,
        SecurityCheckKind.latency => 5,
        SecurityCheckKind.vpn => 0,
        SecurityCheckKind.proxy => 0,
        SecurityCheckKind.httpsDowngrade => 0,
      };

  /// Share of the encryption weight a tier earns. Null means "not
  /// gradeable": for `unknown` the data source reports the check unavailable;
  /// for `personal` it reports a pass marked ungraded, because the link is
  /// known to be encrypted.
  ///
  /// [tkipOffered] lowers a tier stronger than WPA by [tkipPenalty], never
  /// below WPA's own credit: the access point still accepts TKIP, so its
  /// broadcast and multicast frames use it, although this device's own
  /// traffic does not.
  static double? encryptionCreditOf(
    WifiSecurityTier tier, {
    bool tkipOffered = false,
  }) {
    final base = _tierCreditOf(tier);
    if (base == null || !tkipOffered || base <= _legacyWpaCredit) return base;
    final reduced = base - tkipPenalty;
    return reduced < _legacyWpaCredit ? _legacyWpaCredit : reduced;
  }

  /// What still accepting TKIP costs a tier stronger than WPA.
  static const tkipPenalty = 0.25;

  /// WPA's own credit: TKIP alone earns no more than this.
  static const _legacyWpaCredit = 0.30;

  /// The tier table. Exhaustive for the same reason as [weightOf].
  static double? _tierCreditOf(WifiSecurityTier tier) => switch (tier) {
        WifiSecurityTier.unknown => null,
        WifiSecurityTier.personal => null,
        WifiSecurityTier.open => 0.0,
        WifiSecurityTier.oweTransition => 0.0,
        WifiSecurityTier.wep => 0.10,
        WifiSecurityTier.wpa => 0.30,
        WifiSecurityTier.owe => 0.40,
        WifiSecurityTier.wapi => 0.70,
        WifiSecurityTier.wpa2 => 0.85,
        WifiSecurityTier.wpa2wpa3 => 0.90,
        WifiSecurityTier.wpa3 => 1.0,
        WifiSecurityTier.enterprise => 1.0,
        WifiSecurityTier.enterprise192 => 1.0,
      };

  /// Points a single check actually contributed, for the report card. Mirrors
  /// the arithmetic below exactly, so the card cannot overstate a graded pass.
  static int earnedPointsOf(SecurityCheck check) {
    final weight = weightOf(check.kind);
    if (check.informational || check.unavailable || check.ungraded) return 0;
    final credit = check.credit;
    if (credit != null) return (weight * credit).round();
    return check.passed ? weight : 0;
  }

  /// The weight of every check SpotSafe can run, measurable or not.
  static int get _totalWeight => SecurityCheckKind.values
      .fold(0, (sum, kind) => sum + weightOf(kind));

  @override
  Future<Either<Failure, SecurityScore>> call(ScoreParams params) async {
    double earned = 0;
    int possible = 0;
    final unmeasured = <SecurityCheckKind>[];
    final blocked = <SecurityCheckKind>[];
    final ungraded = <SecurityCheckKind>[];

    for (final check in params.checks) {
      final weight = weightOf(check.kind);

      // Weightless kinds are reported to the user and never scored. A proxy
      // that could not be read must not print "Partial — Proxy could not be
      // measured" under a number it could never have changed.
      if (weight == 0) continue;

      // A readout is not a verdict and is never scored. On a kind that
      // carries weight it is named as unmeasured rather than vanishing.
      if (check.informational) {
        unmeasured.add(check.kind);
        continue;
      }

      // A verdict without a grade: real, but worth no particular number of
      // points, so it is left out of both sides rather than guessed at.
      if (check.ungraded && !check.unavailable) {
        ungraded.add(check.kind);
        continue;
      }

      if (check.unavailable) {
        switch (check.cause) {
          // The network stopped the probe. Keeping the weight with zero
          // earned is the only honest option: excluding it would reward the
          // network that blocks the most checks. A probe that did not say
          // why it could not run is counted the same way, because excluding
          // it would be the outcome most favourable to the network with
          // nothing measured to earn it.
          case UnavailableCause.network:
          case null:
            blocked.add(check.kind);
            possible += weight;
          case UnavailableCause.platform:
          case UnavailableCause.permission:
          case UnavailableCause.device:
          case UnavailableCause.notOverWifi:
            unmeasured.add(check.kind);
        }
        continue;
      }

      possible += weight;

      // A graded check carries the share of its weight it earned; everything
      // else is all or nothing, so a failed latency probe costs its whole
      // weight whatever its milliseconds were.
      final credit = check.credit;
      if (credit != null) {
        earned += weight * credit;
      } else if (check.passed) {
        earned += weight;
      }
    }

    // Kinds that were never emitted at all are unmeasured too, so the coverage
    // the UI reports covers the whole check list and not just what arrived.
    // Weightless kinds are left out for the same reason they are skipped
    // above: their absence cannot change the number.
    for (final kind in SecurityCheckKind.values) {
      if (weightOf(kind) == 0) continue;
      final emitted = params.checks.any((c) => c.kind == kind);
      if (!emitted && !unmeasured.contains(kind)) unmeasured.add(kind);
    }

    if (possible == 0) {
      return Right(SecurityScore.unmeasurable(
        totalWeight: _totalWeight,
        unmeasured: List.unmodifiable(unmeasured),
        blockedByNetwork: List.unmodifiable(blocked),
        ungraded: List.unmodifiable(ungraded),
      ));
    }

    return Right(SecurityScore(
      value: (earned / possible * 100).round().clamp(0, 100),
      measuredWeight: possible,
      totalWeight: _totalWeight,
      unmeasured: List.unmodifiable(unmeasured),
      blockedByNetwork: List.unmodifiable(blocked),
      ungraded: List.unmodifiable(ungraded),
    ));
  }
}
