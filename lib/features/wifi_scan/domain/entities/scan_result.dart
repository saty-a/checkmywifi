import 'package:equatable/equatable.dart';

import 'security_check.dart';
import 'security_verdict.dart';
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
    this.ungraded = const <SecurityCheckKind>[],
  });

  /// Nothing measurable: no score exists.
  const SecurityScore.unmeasurable({
    required this.totalWeight,
    required this.unmeasured,
    this.blockedByNetwork = const <SecurityCheckKind>[],
    this.ungraded = const <SecurityCheckKind>[],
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

  /// Kinds excluded from the score because this device could not measure
  /// them — the platform has no API, a permission was not granted, the clock
  /// is wrong — or because they never returned a verdict at all. Never
  /// because the network blocked them, and never a weightless kind, which
  /// could not have changed the number anyway.
  final List<SecurityCheckKind> unmeasured;

  /// Kinds whose probe the network itself prevented, plus any probe that
  /// could not run without saying why. They keep their weight and earn none
  /// of it, so a network that blocks the most checks cannot score best;
  /// [isInconclusive] tells the UI to say so.
  final List<SecurityCheckKind> blockedByNetwork;

  /// Kinds whose verdict was measured but whose grade could not be — iOS
  /// reports "WPA/WPA2/WPA3 Personal" without saying which. Excluded from both
  /// sides of the ratio, like [unmeasured], but the check itself is real and
  /// is rendered as a pass, not as "could not be measured".
  final List<SecurityCheckKind> ungraded;

  /// True when every check SpotSafe knows about returned a graded verdict.
  bool get isComplete =>
      value != null &&
      unmeasured.isEmpty &&
      blockedByNetwork.isEmpty &&
      ungraded.isEmpty;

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
  List<Object?> get props => [
        value,
        measuredWeight,
        totalWeight,
        unmeasured,
        blockedByNetwork,
        ungraded,
      ];
}

/// The complete result of a WiFi security scan.
class ScanResult extends Equatable {
  const ScanResult({
    required this.wifiInfo,
    required this.checks,
    required this.score,
    required this.verdict,
    required this.timestamp,
  });

  final WifiInfo wifiInfo;
  final List<SecurityCheck> checks;
  final SecurityScore score;

  /// The headline answer — secure, caution, not secure or inconclusive —
  /// decided from the findings themselves rather than from [score].
  final SecurityVerdict verdict;

  final DateTime timestamp;

  /// 0–100, or null when nothing could be measured.
  int? get scoreValue => score.value;

  /// The checks that are graded at all: every verdict, plus every check that
  /// could not run. An informational readout — "no VPN tunnel is carrying
  /// traffic" — is excluded.
  List<SecurityCheck> get gradedChecks =>
      checks.where((c) => !c.informational).toList(growable: false);

  /// Checks that returned a verdict — a pass or a failure.
  List<SecurityCheck> get measuredChecks =>
      checks.where((c) => c.isVerdict).toList(growable: false);

  /// Informational readouts, rendered neutrally and never tallied.
  List<SecurityCheck> get informationalChecks =>
      checks.where((c) => c.informational).toList(growable: false);

  int get gradedCount => gradedChecks.length;

  /// Denominator of the headline tally "n of m checks passed": the checks
  /// that returned a verdict. A check that could not run is neither a pass
  /// nor a failure, so counting it here made an iPhone on which everything
  /// measurable passed read "4 of 6 checks passed", as if two had failed.
  /// What could not run is told apart by [unmeasurableCount],
  /// [unconfirmedCount], [notOverWifiCount] and [blockedCount].
  int get measuredCount => measuredChecks.length;

  int get passedCount => checks.where((c) => c.passed).length;

  int get failedCount => checks.where((c) => c.failed).length;

  /// Every check that could not run, whatever stopped it. It mixes the
  /// device's limits with the network's blocking, so screens that can tell
  /// them apart show [unmeasurableCount], [unconfirmedCount],
  /// [notOverWifiCount] and [blockedCount] instead. Those four add up to
  /// this one.
  int get unavailableCount => checks.where((c) => c.unavailable).length;

  /// Checks this device could not measure: the platform has no API for
  /// them, a permission was not granted, or a setting on this phone, such as
  /// Private DNS, kept the probe away from this network. They say nothing
  /// about the network, and the score excludes them.
  int get unmeasurableCount => checks
      .where((c) =>
          c.unavailable &&
          switch (c.cause) {
            UnavailableCause.platform || UnavailableCause.permission => true,
            UnavailableCause.device => !_datesMismatch(c),
            UnavailableCause.network ||
            UnavailableCause.notOverWifi ||
            null =>
              false,
          })
      .length;

  /// Checks whose result could not be trusted either way: certificate dates
  /// that did not fit this phone's clock. A wrong clock causes that, and so
  /// does a network that presents fake certificates, so these are not
  /// counted as a limit of the device. The score excludes them.
  int get unconfirmedCount => checks.where(_datesMismatch).length;

  /// The certificate check is the only one that compares dates from the
  /// network with this phone's clock, so it is the only one whose device
  /// cause the network can produce.
  static bool _datesMismatch(SecurityCheck c) =>
      c.unavailable &&
      c.kind == SecurityCheckKind.tls &&
      c.cause == UnavailableCause.device;

  /// Checks that travelled through a VPN or over another network instead of
  /// this Wi-Fi. They are neither the device's limits nor the network's
  /// blocking, so they are counted apart from both, and the score excludes
  /// them.
  int get notOverWifiCount => checks
      .where(
          (c) => c.unavailable && c.cause == UnavailableCause.notOverWifi)
      .length;

  /// Checks this network stopped from completing. A check that could not run
  /// without saying why is counted here too, as the score counts it: as
  /// zero, not as a limit of the device.
  int get blockedCount => checks
      .where((c) =>
          c.unavailable &&
          (c.cause == UnavailableCause.network || c.cause == null))
      .length;

  /// Looks a check up by what it measures. Null when the check was not emitted.
  SecurityCheck? checkOf(SecurityCheckKind kind) {
    for (final check in checks) {
      if (check.kind == kind) return check;
    }
    return null;
  }

  @override
  List<Object?> get props => [wifiInfo, checks, score, verdict, timestamp];
}
