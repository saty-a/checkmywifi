import 'package:equatable/equatable.dart';

/// Identifies a check by what it measures, not by how it is labelled.
///
/// The scorer switches on this exhaustively, so a new kind is a compile error
/// until it has been given a weight. Renaming a display label can therefore no
/// longer silently stop a penalty from applying.
enum SecurityCheckKind {
  encryption,
  evilTwin,
  captivePortal,
  dns,
  tls,
  latency,
  vpn,

  /// Whether an HTTP proxy or a proxy auto-config file is set for this
  /// network. Read from the operating system, never guessed. Informational:
  /// a proxy is not a vulnerability by itself, but whoever runs it sees the
  /// traffic that is not end-to-end encrypted, so the verdict cautions on it.
  proxy,

  /// Whether something on this network answers plain `http://` requests in
  /// place of sites that only ever redirect to HTTPS: what an SSL stripping
  /// attack does, and a content filter's block page too. Certificates are
  /// never involved, so the TLS check cannot see it. It carries no weight in
  /// the score; a finding moves the verdict to caution.
  httpsDowngrade,
}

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

  /// Something on this device, not the network, made the result meaningless:
  /// a clock so far off that no certificate can be validated. Excluded from
  /// the score like a platform limit, because it says nothing about the
  /// network — but the user is told, because only they can fix it.
  device,

  /// The probe did not travel over this Wi-Fi: it went through a VPN tunnel,
  /// or over another network such as mobile data. What it found describes
  /// that path, so it is neither a pass nor a failure for the Wi-Fi, and the
  /// Wi-Fi did not block it either. Excluded from the score; the verdict says
  /// which path the probes took.
  notOverWifi,
}

/// How serious a failed check is for the question "is this Wi-Fi secure?".
///
/// The probe that measured the failure sets it, because only the probe knows
/// which of its signals tripped: an open network and a TKIP network both fail
/// the encryption check, but only one of them sends traffic in the clear.
enum FindingSeverity {
  /// The network is not safe to use as it is: traffic can be read or
  /// redirected by someone else.
  critical,

  /// Something is off and worth knowing, but it does not by itself expose the
  /// user's traffic.
  warning,
}

/// The result of a single security diagnostic check.
class SecurityCheck extends Equatable {
  const SecurityCheck({
    required this.kind,
    required this.name,
    required this.status,
    required this.detail,
    this.cause,
    this.severity,
    this.credit,
    this.ungraded = false,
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

  /// Set only when [status] is [SecurityCheckStatus.failed]: how much the
  /// failure matters to the verdict. Null on a failure means the verdict falls
  /// back to the default for the check's kind.
  final FindingSeverity? severity;

  /// Share of this check's score weight the measurement earned, 0.0–1.0.
  ///
  /// Null for an all-or-nothing check, where a pass earns the whole weight.
  /// The encryption check sets it, because "secured" spans schemes from
  /// unbreakable to broken: the grade travels with the check that measured it,
  /// so the card and the arithmetic read one value instead of two.
  final double? credit;

  /// True when the verdict was measured but its grade could not be. iOS says a
  /// network is "WPA/WPA2/WPA3 Personal" without saying which, so the link is
  /// known to be encrypted while the points that encryption earns are not.
  /// The scorer excludes an ungraded check from both sides of the ratio, the
  /// same way it excludes a platform limit, instead of inventing a grade.
  final bool ungraded;

  /// For an [SecurityCheckStatus.informational] check: whether the thing it
  /// looks for was there. True for a live VPN tunnel, false when its absence
  /// was confirmed, null when neither could be established.
  final bool? present;

  /// Average of the completed TCP-handshake samples, in milliseconds.
  ///
  /// Only set on the latency check, and null when no sample completed — the
  /// check is then unavailable with a network cause, never a pass or a fast
  /// reading.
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
        severity,
        credit,
        ungraded,
        present,
        latencyMs,
        minLatencyMs,
        jitterMs,
      ];
}
