import 'package:equatable/equatable.dart';

import 'security_check.dart';
import 'wifi_info.dart';

/// A security score and an honest account of what it was computed from.
///
/// [value] is a percentage of the weight that actually counted on this device,
/// so the number means the same thing everywhere: "of everything SpotSafe was
/// able to weigh here, this much was sound". It is null when nothing at all
/// could be measured, because absence of evidence is not a score — the UI must
/// render an indeterminate placeholder in that case.
class SecurityScore extends Equatable {
  const SecurityScore({
    required this.value,
    required this.measuredWeight,
    required this.totalWeight,
    required this.unmeasured,
    this.blockedByNetwork = const <SecurityCheckKind>[],
  });

  /// Nothing measurable: no score exists.
  const SecurityScore.unmeasurable({
    required this.totalWeight,
    required this.unmeasured,
    this.blockedByNetwork = const <SecurityCheckKind>[],
  })  : value = null,
        measuredWeight = 0;

  /// 0–100, or null when nothing could be weighed.
  final int? value;

  /// Weight that counted toward the score: the checks that produced a verdict,
  /// plus any this network blocked, which count as zero rather than being
  /// quietly excluded.
  final int measuredWeight;

  /// Weight of every check SpotSafe can run, measurable or not.
  final int totalWeight;

  /// Kinds excluded from the score because this platform or this device's
  /// permissions made them impossible — never because the network blocked them.
  final List<SecurityCheckKind> unmeasured;

  /// Kinds whose probe the network itself prevented. They keep their weight and
  /// earn none of it, so a network that blocks the most checks cannot score
  /// best; [isInconclusive] tells the UI to say so instead of printing a band.
  final List<SecurityCheckKind> blockedByNetwork;

  /// True when every check SpotSafe knows about returned a verdict.
  bool get isComplete =>
      value != null && unmeasured.isEmpty && blockedByNetwork.isEmpty;

  /// True when a score exists but some checks could not run at all (every iOS
  /// device, where the radio data Apple withholds makes encryption and
  /// evil-twin detection impossible).
  bool get isPartial => value != null && unmeasured.isNotEmpty;

  /// True when this network stopped one or more probes from completing. The
  /// score is then a floor, not a verdict, and must not be labelled "Safe".
  bool get isInconclusive => blockedByNetwork.isNotEmpty;

  /// Fraction of the total weight that counted, 0.0–1.0.
  double get coverage => totalWeight == 0 ? 0 : measuredWeight / totalWeight;

  @override
  List<Object?> get props =>
      [value, measuredWeight, totalWeight, unmeasured, blockedByNetwork];
}

/// The complete result of a WiFi security scan.
class ScanResult extends Equatable {
  const ScanResult({
    required this.wifiInfo,
    required this.checks,
    required this.score,
    required this.timestamp,
  });

  final WifiInfo wifiInfo;
  final List<SecurityCheck> checks;
  final SecurityScore score;
  final DateTime timestamp;

  /// 0–100, or null when nothing could be measured.
  int? get scoreValue => score.value;

  /// The checks that are graded at all. An informational readout — "no VPN
  /// tunnel is carrying traffic" — is excluded, so simply not running a VPN
  /// can no longer drag the headline "n of m checks passed" figure down.
  List<SecurityCheck> get gradedChecks =>
      checks.where((c) => !c.informational).toList(growable: false);

  /// Checks that returned a verdict — a pass or a failure.
  List<SecurityCheck> get measuredChecks =>
      checks.where((c) => c.isVerdict).toList(growable: false);

  /// Informational readouts, rendered neutrally and never tallied.
  List<SecurityCheck> get informationalChecks =>
      checks.where((c) => c.informational).toList(growable: false);

  /// Denominator of the headline tally: the graded checks only.
  int get gradedCount => gradedChecks.length;

  int get passedCount => checks.where((c) => c.passed).length;

  int get failedCount => checks.where((c) => c.failed).length;

  int get unavailableCount => checks.where((c) => c.unavailable).length;

  /// Looks a check up by what it measures. Null when the check was not emitted.
  SecurityCheck? checkOf(SecurityCheckKind kind) {
    for (final check in checks) {
      if (check.kind == kind) return check;
    }
    return null;
  }

  @override
  List<Object?> get props => [wifiInfo, checks, score, timestamp];
}
