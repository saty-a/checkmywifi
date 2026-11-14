import 'package:equatable/equatable.dart';

/// Identifies a check by what it measures, not by how it is labelled.
///
/// The scorer switches on this exhaustively, so a new kind is a compile error
/// until it has been given a weight. Renaming a display label can therefore no
/// longer silently stop a penalty from applying.
enum SecurityCheckKind { encryption, evilTwin, captivePortal, dns, tls, latency, vpn }

/// The four outcomes a check can really have.
///
/// A probe that could not run is neither a pass nor a fail — see
/// [UnavailableCause] for whether the scorer may exclude it or must count it as
/// zero. A readout that is not a judgement at all is [informational]: it must
/// be rendered neutrally and never counted in a "n of m checks passed" figure.
enum SecurityCheckStatus {
  passed,
  failed,

  /// The check could not run. Never rendered as a pass.
  unavailable,

  /// A measurement that is reported but not graded — SpotSafe observing that
  /// no VPN tunnel is carrying traffic is a fact about the device, not a
  /// vulnerability in the network.
  informational,
}

/// Why a check could not run. The distinction matters to the score: a limit of
/// the platform or of the permissions granted is not evidence about the
/// network, but a network that blocks the probe is.
enum UnavailableCause {
  /// The platform has no API for it at all — iOS cannot scan access points.
  platform,

  /// A permission the measurement needs was not granted on this device.
  permission,

  /// The network itself prevented the measurement: a timeout, a refused
  /// connection, a resolver that did not answer. Scored as zero, never
  /// excluded: blocking the most probes must not earn the best score.
  network,
}

/// The result of a single security diagnostic check.
class SecurityCheck extends Equatable {
  const SecurityCheck({
    required this.kind,
    required this.name,
    required this.status,
    required this.detail,
    this.cause,
    this.credit,
    this.present,
    this.latencyMs,
    this.minLatencyMs,
    this.jitterMs,
  });

  final SecurityCheckKind kind;

  /// Display label only. Never match on it — match on [kind].
  final String name;

  final SecurityCheckStatus status;

  /// What the check actually observed, in its own words: real issuers, dates,
  /// addresses, status codes, interface names and millisecond figures.
  final String detail;

  /// Set only when [status] is [SecurityCheckStatus.unavailable]. The probe
  /// that caught the exception says which kind of obstacle it hit, so the
  /// scorer does not have to guess whether to exclude or to penalise.
  final UnavailableCause? cause;

  /// Share of this check's score weight the measurement earned, 0.0–1.0.
  ///
  /// Null for an all-or-nothing check, where a pass earns the whole weight.
  /// The encryption check sets it, because "secured" spans schemes from
  /// unbreakable to broken: the grade travels with the check that measured it,
  /// so the card and the arithmetic read one value instead of two.
  final double? credit;

  /// For an [SecurityCheckStatus.informational] check: whether the thing it
  /// looks for was there. True for a live VPN tunnel, false when its absence
  /// was confirmed, null when neither could be established.
  final bool? present;

  /// Average of the completed TCP-handshake samples, in milliseconds.
  ///
  /// Only set on the latency check, and null when the path was unreachable —
  /// so `latencyMs == null && status == failed` means "no route", not "fast".
  final int? latencyMs;

  /// Fastest completed sample, in milliseconds. Latency check only.
  final int? minLatencyMs;

  /// Mean absolute difference between consecutive samples, in milliseconds.
  /// Latency check only.
  final int? jitterMs;

  /// True only for a measured pass. Kept so a widget can ask the common
  /// question, but [status] is the truth: `!passed` includes "unavailable".
  bool get passed => status == SecurityCheckStatus.passed;

  bool get failed => status == SecurityCheckStatus.failed;

  bool get unavailable => status == SecurityCheckStatus.unavailable;

  bool get informational => status == SecurityCheckStatus.informational;

  /// True when this check returned a verdict that belongs in a pass/fail
  /// tally. An informational readout does not.
  bool get isVerdict =>
      status == SecurityCheckStatus.passed ||
      status == SecurityCheckStatus.failed;

  /// True for a pass that earned less than its full weight — encrypted, but
  /// not with the strongest scheme available. Rendered as partial credit
  /// rather than with the same green badge WPA3-SAE gets.
  bool get isPartialCredit => passed && credit != null && credit! < 1.0;

  @override
  List<Object?> get props => [
        kind,
        name,
        status,
        detail,
        cause,
        credit,
        present,
        latencyMs,
        minLatencyMs,
        jitterMs,
      ];
}
