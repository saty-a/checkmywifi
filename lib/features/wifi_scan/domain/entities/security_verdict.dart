import 'package:equatable/equatable.dart';

import 'security_check.dart';

/// The answer to the one question the app exists for: is the Wi-Fi this
/// device is connected to secure right now?
///
/// It is decided from what failed and what could not be measured, not from
/// the score. A score is an average, and an average can hide the one finding
/// that matters: a network that intercepts TLS still passes the other checks,
/// and used to be labelled "Safe" at 85/100.
enum VerdictLevel {
  /// Every check the verdict needs was measured, and none of them found a
  /// problem.
  secure,

  /// Nothing exposes the traffic outright, but something is off and worth
  /// acting on.
  caution,

  /// At least one critical finding: traffic on this network can be read or
  /// redirected by someone else.
  notSecure,

  /// No critical finding, but a check the verdict needs gave no clear result
  /// for this Wi-Fi, or a captive portal stands in front of the internet.
  /// Saying "secure" here would be a guess.
  inconclusive,
}

/// Why the verdict is what it is. Each code maps to one sentence and one piece
/// of advice in the string table; the engine decides which apply.
enum VerdictReasonCode {
  // Critical: the network is not secure.
  openNetwork,
  wepEncryption,
  tlsIntercepted,
  dnsRedirected,
  evilTwin,

  // Warnings: use with caution.
  wpaTkipEncryption,
  enhancedOpen,
  dnsTampering,
  evilTwinSuspicious,
  proxyInUse,
  httpsDowngrade,

  // What stops a confident answer.
  captivePortal,
  encryptionNeedsPermission,
  encryptionUnreadable,
  checksBlocked,

  /// The certificate check saw dates that do not fit this device's clock.
  /// The name is historical: the dates come from the network, so either the
  /// clock is wrong or the network presents fake certificates, and the copy
  /// says both. Never raised behind a sign-in page, which can serve an
  /// expired certificate of its own, or when the probes took another path.
  deviceClockWrong,

  /// The path probes travelled over another network (mobile data), not this
  /// Wi-Fi, so they could not test it. Kept beside a critical finding,
  /// unlike the VPN lines: its advice removes no protection.
  checksOffWifi,

  /// The path probes ran through the VPN, so they tested the tunnel's path
  /// rather than this Wi-Fi's: a pass there vouches for nothing here. Left
  /// out beside a critical finding: its advice is to turn the VPN off and
  /// scan again, and a new scan cannot lift "not secure", so following it
  /// would only remove protection.
  checksThroughVpn,

  /// A VPN was on while the route the probes took went unread, so they may
  /// have tested the tunnel's path rather than this Wi-Fi's. iOS leaves the
  /// route unread when its path monitor does not answer in time, or when it
  /// prefers an interface it does not name, and a full-tunnel VPN may then
  /// carry the probes. Left out beside a critical finding, for the reason
  /// [checksThroughVpn] is.
  checksMayUseVpn,

  /// Strict Private DNS sent the DNS probe to the provider the user chose,
  /// so this network's own DNS server was never asked and is untested. Left
  /// out beside a critical finding: its advice is to turn Private DNS off
  /// and scan again, which would only remove protection there.
  dnsThroughPrivateDns,

  // Context that does not change the level.
  vpnActive,

  /// Private DNS in automatic mode: lookups still go to this network's DNS
  /// server, but encrypted. Strict mode is [dnsThroughPrivateDns] instead.
  privateDns,

  /// A password-protected link whose WPA version the system did not report.
  personalVersionUndisclosed,

  /// An 802.1X link whose WPA version the system did not report. Apart from
  /// the personal one because there is no password and usually no router of
  /// the user's own: only the network's administrator knows the version.
  enterpriseVersionUndisclosed,
  wpsAdvertised,
}

/// How a reason reads: it decides the icon and colour next to it.
enum VerdictTone { critical, warning, unknown, positive, info }

/// How one check reads beside the verdict. The verdict decides it, so a tile
/// can never look better or worse than the answer above it: a failed latency
/// probe the verdict ignores is not drawn like an intercepted certificate,
/// and an Enhanced Open pass the verdict warns about is not a plain green
/// tick.
enum CheckTone {
  /// A measured pass the verdict holds nothing against.
  good,

  /// A pass that earned only part of its score weight and that the verdict
  /// holds nothing against — WPA2, say. Still good news: the shortfall is a
  /// matter of points, which is the score's business, not the answer's.
  partial,

  /// Worth a closer look without making the network unsafe: a warning the
  /// verdict lists against this check (Enhanced Open, DNS filtering, a proxy,
  /// a sign-in page), or a failure the verdict sets aside — latency, which is
  /// not a security property, or a TLS or DNS failure measured behind a
  /// sign-in page, which describes the portal rather than the network, or
  /// measured through a VPN or over another network, which describes that
  /// path.
  caution,

  /// A finding that makes the network not secure.
  critical,

  /// Not a verdict at all: the check could not run, or it is a readout.
  neutral,
}

class VerdictReason extends Equatable {
  const VerdictReason(this.code, this.tone, {this.kind});

  final VerdictReasonCode code;
  final VerdictTone tone;

  /// The check this reason came from, when there is exactly one.
  final SecurityCheckKind? kind;

  @override
  List<Object?> get props => [code, tone, kind];
}

class SecurityVerdict extends Equatable {
  const SecurityVerdict({required this.level, required this.reasons});

  final VerdictLevel level;

  /// Ordered most serious first: critical, warning, unknown, then context.
  final List<VerdictReason> reasons;

  bool has(VerdictReasonCode code) => reasons.any((r) => r.code == code);

  /// True when a VPN tunnel was carrying traffic while the network itself was
  /// found wanting: the network is still what it is, but the user's traffic
  /// is wrapped in the tunnel's encryption.
  bool get mitigatedByVpn =>
      has(VerdictReasonCode.vpnActive) &&
      (level == VerdictLevel.notSecure || level == VerdictLevel.caution);

  /// The most serious finding this verdict holds against [kind]: critical,
  /// warning, or null when nothing it lists comes from that check. Unknowns
  /// and context (a VPN, Private DNS, WPS) are not findings, so they never
  /// count here.
  FindingSeverity? severityFor(SecurityCheckKind kind) {
    FindingSeverity? worst;
    for (final reason in reasons) {
      if (reason.kind != kind) continue;
      if (reason.tone == VerdictTone.critical) return FindingSeverity.critical;
      if (reason.tone == VerdictTone.warning) worst = FindingSeverity.warning;
    }
    return worst;
  }

  /// How [check] should read beside this verdict. Every screen that draws a
  /// single check asks this one question, so the report's cards and the
  /// dashboard's lines and tiles cannot disagree with each other or with the
  /// headline.
  ///
  /// A failure the verdict does not list is a caution, never critical: the
  /// verdict sets aside latency, and TLS or DNS failures behind a sign-in
  /// page or measured off this Wi-Fi, because they say nothing about whether
  /// the network is secure.
  CheckTone toneOf(SecurityCheck check) {
    final finding = severityFor(check.kind);
    return switch (check.status) {
      SecurityCheckStatus.unavailable => CheckTone.neutral,
      _ when finding == FindingSeverity.critical => CheckTone.critical,
      _ when finding == FindingSeverity.warning => CheckTone.caution,
      SecurityCheckStatus.failed => CheckTone.caution,
      SecurityCheckStatus.passed =>
        check.isPartialCredit ? CheckTone.partial : CheckTone.good,
      SecurityCheckStatus.informational => CheckTone.neutral,
    };
  }

  @override
  List<Object?> get props => [level, reasons];
}
