import 'package:flutter/material.dart';

import '../../../core/constants/app_strings.dart';
import '../../wifi_scan/domain/entities/security_check.dart';
import '../../wifi_scan/domain/entities/security_verdict.dart';
import '../../wifi_scan/domain/entities/wifi_info.dart';
import '../../wifi_scan/domain/usecases/calculate_security_score_usecase.dart';

/// Display metadata derived from a [SecurityCheck] for bento card rendering.
///
/// Everything here is keyed off [SecurityCheck.kind], never off the display
/// name: the name is what the user reads, the kind is what the check measured.
/// Every switch below is exhaustive over the enum, so adding a check kind or a
/// status is a compile error until it has been given a label, an icon and a
/// remediation line — it can no longer fall through to a generic green default.
class CheckDisplayInfo {
  const CheckDisplayInfo({
    required this.kind,
    required this.name,
    required this.detail,
    required this.status,
    required this.cause,
    required this.present,
    required this.icon,
    required this.weight,
    required this.earnedPoints,
    required this.credit,
    required this.tone,
    this.ungraded = false,
    this.severity,
    this.behindPortal = false,
    this.tier,
    this.latencyMs,
    this.minLatencyMs,
    this.jitterMs,
  });

  final SecurityCheckKind kind;
  final String name;

  /// What the check actually observed, in its own words. One to three real
  /// sentences: issuers, dates, addresses, status codes, interface names.
  final String detail;

  final SecurityCheckStatus status;

  /// Why an unavailable check could not run. Null for every other status.
  final UnavailableCause? cause;

  /// For an informational readout: whether what it looks for was there.
  final bool? present;

  final IconData icon;

  /// Points of the 100-point score this check is worth when it can be
  /// measured. Read from the scorer itself, so the card and the arithmetic
  /// cannot drift apart.
  final int weight;

  /// Points this check actually contributed — computed by the same function
  /// the score uses. A graded pass no longer prints the full weight next to a
  /// green badge: an Enhanced Open network that earned 12 of 30 says so.
  final int earnedPoints;

  /// The graded share, 0.0–1.0, or null for an all-or-nothing check.
  final double? credit;

  /// A pass whose grade was not reported — encrypted, WPA version unknown.
  final bool ungraded;

  /// How much a failure matters to the verdict; null unless [failed].
  final FindingSeverity? severity;

  /// How the verdict reads this check ([SecurityVerdict.toneOf]). The card's
  /// colour comes from it, so the card cannot look worse or better than the
  /// headline: a latency failure the verdict ignores is not red, and an
  /// Enhanced Open pass the verdict warns about is not green.
  final CheckTone tone;

  /// True for a TLS or DNS check measured while a captive portal stood in
  /// front of the internet. The verdict sets such a failure aside, because it
  /// may describe the portal rather than the network.
  final bool behindPortal;

  /// The encryption tier this network was graded on, so a partial-credit
  /// hint can name the scheme and an ungraded hint can tell a password from
  /// an 802.1X sign-in. Null when the caller did not supply it.
  final WifiSecurityTier? tier;

  /// Average of the completed TCP-handshake samples. Latency check only, and
  /// null when nothing completed — "unreachable", not "fast".
  final int? latencyMs;
  final int? minLatencyMs;
  final int? jitterMs;

  /// Builds the card for [check] as [verdict] reads it. [tier] is the
  /// network's encryption tier, used only to word the partial-credit and
  /// ungraded hints.
  factory CheckDisplayInfo.fromCheck(
    SecurityCheck check, {
    required SecurityVerdict verdict,
    WifiSecurityTier? tier,
  }) {
    return CheckDisplayInfo(
      kind: check.kind,
      name: nameOf(check.kind),
      detail: check.detail,
      status: check.status,
      cause: check.cause,
      present: check.present,
      icon: _iconFor(check.kind),
      weight: CalculateSecurityScoreUseCase.weightOf(check.kind),
      earnedPoints: CalculateSecurityScoreUseCase.earnedPointsOf(check),
      credit: check.credit,
      tone: verdict.toneOf(check),
      ungraded: check.ungraded,
      severity: check.severity,
      behindPortal: verdict.has(VerdictReasonCode.captivePortal) &&
          (check.kind == SecurityCheckKind.tls ||
              check.kind == SecurityCheckKind.dns),
      tier: tier,
      latencyMs: check.latencyMs,
      minLatencyMs: check.minLatencyMs,
      jitterMs: check.jitterMs,
    );
  }

  bool get passed => status == SecurityCheckStatus.passed;
  bool get failed => status == SecurityCheckStatus.failed;
  bool get unavailable => status == SecurityCheckStatus.unavailable;
  bool get informational => status == SecurityCheckStatus.informational;

  /// A pass that earned less than its full weight: encrypted, with a scheme
  /// the score grades below WPA3. Nothing is implied about what this access
  /// point could have used instead.
  bool get isPartialCredit => passed && credit != null && credit! < 1.0;

  /// For an informational readout, whether "present" is the reassuring
  /// answer. A live VPN is good news; a proxy in the path is a caution.
  bool get presenceIsGood => kind != SecurityCheckKind.proxy;

  /// True when the latency probe completed at least one sample, so the
  /// measured milliseconds exist and are worth printing as a number.
  bool get hasLatencyNumbers =>
      latencyMs != null && minLatencyMs != null && jitterMs != null;

  /// The badge under the detail text. Five real outcomes: a full pass, a pass
  /// that earned part of its weight, a measured failure, a probe that could
  /// not run, and a readout that is not a verdict at all.
  String get statusLabel => switch (status) {
        SecurityCheckStatus.passed => ungraded
            ? AppStrings.checkEncryptedUngraded
            : isPartialCredit
                ? AppStrings.checkPartialCredit
                : AppStrings.checkPassed,
        SecurityCheckStatus.failed => AppStrings.checkFailed,
        SecurityCheckStatus.unavailable => AppStrings.checkUnavailable,
        SecurityCheckStatus.informational => switch ((kind, present)) {
            (SecurityCheckKind.proxy, true) => AppStrings.checkProxyInUse,
            (SecurityCheckKind.proxy, false) => AppStrings.checkProxyNone,
            (_, true) => AppStrings.checkInUse,
            (_, false) => AppStrings.checkNotInUse,
            (_, null) => AppStrings.checkStateUnknown,
          },
      };

  IconData get statusIcon => switch (status) {
        SecurityCheckStatus.passed => isPartialCredit
            ? Icons.check_circle_outline_rounded
            : Icons.check_circle_rounded,
        SecurityCheckStatus.failed => Icons.warning_amber_rounded,
        SecurityCheckStatus.unavailable => Icons.help_outline_rounded,
        SecurityCheckStatus.informational => Icons.info_outline_rounded,
      };

  /// What this check contributed to the score, in points, stated the same way
  /// the arithmetic computed it.
  String get pointsLine {
    if (informational || weight == 0) return AppStrings.scoreNotScored;
    if (ungraded) return AppStrings.scoreUngraded;
    if (unavailable) {
      return switch (cause) {
        // The scorer keeps the weight and awards none of it, both for a
        // probe the network stopped and for one that never said why it
        // could not run. Calling the second "excluded" contradicted the
        // score basis above the cards.
        UnavailableCause.network || null => AppStrings.scoreBlocked(weight),
        // Another path carried the probe: not zero, because this Wi-Fi did
        // not block it, and not a limit of this device either.
        UnavailableCause.notOverWifi => AppStrings.scoreNotOverWifi,
        UnavailableCause.platform ||
        UnavailableCause.permission ||
        UnavailableCause.device =>
          AppStrings.scoreExcluded,
      };
    }
    return AppStrings.scoreEarned(earnedPoints, weight);
  }

  /// What the finding means and what to do about it, or null when there is
  /// nothing to act on. A failure gets the advice for its own kind; a check
  /// that could not run says what stopped it and whether it was excluded,
  /// counted as zero, or never tested this Wi-Fi; a readout gets its advice
  /// only when it confirmed an absence.
  String? get guidance => switch (status) {
        SecurityCheckStatus.passed => ungraded
            ? _ungradedHint
            : isPartialCredit
                ? _partialCreditHint
                : null,
        // Behind a sign-in page the verdict sets a TLS or DNS failure aside,
        // so the card must not say "do not sign in" while the verdict says
        // to sign in first.
        SecurityCheckStatus.failed =>
          behindPortal ? AppStrings.checkBehindPortalHint : _fixFor(kind, tone),
        SecurityCheckStatus.unavailable => switch (cause) {
            // A probe that gave no reason is read the way the score and the
            // dashboard read it: like one the network blocked.
            UnavailableCause.network || null => AppStrings.checkBlockedHint,
            UnavailableCause.notOverWifi => AppStrings.checkNotOverWifiHint,
            UnavailableCause.device => _deviceHint,
            UnavailableCause.platform ||
            UnavailableCause.permission =>
              AppStrings.checkUnavailableHint,
          },
        // Advice belongs to the unreassuring answer: no VPN, or a proxy.
        SecurityCheckStatus.informational => present == null ||
                present == presenceIsGood
            ? null
            : _fixFor(kind, tone),
      };

  /// One device hint could not be true for every kind. The certificate
  /// check's dates come from the network, so the network can cause its
  /// device cause; the DNS check gets one only under strict Private DNS,
  /// where the lookups never reached this network's server.
  String get _deviceHint => switch (kind) {
        SecurityCheckKind.tls => AppStrings.checkClockHint,
        SecurityCheckKind.dns => AppStrings.checkPrivateDnsHint,
        SecurityCheckKind.encryption ||
        SecurityCheckKind.evilTwin ||
        SecurityCheckKind.captivePortal ||
        SecurityCheckKind.latency ||
        SecurityCheckKind.vpn ||
        SecurityCheckKind.proxy ||
        SecurityCheckKind.httpsDowngrade =>
          AppStrings.checkDeviceHint,
      };

  /// The ungraded line for this kind of link. An 802.1X link has no Wi-Fi
  /// password and usually no router of the user's own, so it gets its own.
  /// The network's tier says which; there is no platform to ask, so each
  /// line holds on Android and iPhone alike.
  String get _ungradedHint => switch (tier) {
        WifiSecurityTier.personal => AppStrings.checkUngradedPersonalHint,
        WifiSecurityTier.enterprise ||
        WifiSecurityTier.enterprise192 =>
          AppStrings.checkUngradedEnterpriseHint,
        // These tiers name their version, so the scan never marks them
        // ungraded; the generic line is only a fallback for a caller that
        // gave no tier.
        WifiSecurityTier.unknown ||
        WifiSecurityTier.open ||
        WifiSecurityTier.oweTransition ||
        WifiSecurityTier.owe ||
        WifiSecurityTier.wep ||
        WifiSecurityTier.wpa ||
        WifiSecurityTier.wpa2 ||
        WifiSecurityTier.wpa2wpa3 ||
        WifiSecurityTier.wpa3 ||
        WifiSecurityTier.wapi ||
        null =>
          AppStrings.checkUngradedHint,
      };

  /// Names the scheme the network uses, never what its router could
  /// support: the app cannot know that, so it does not imply the network
  /// could do better.
  String get _partialCreditHint {
    final scheme = switch (tier) {
      WifiSecurityTier.wpa2 => AppStrings.schemeWpa2,
      WifiSecurityTier.wpa2wpa3 => AppStrings.schemeWpa2Wpa3,
      WifiSecurityTier.wapi => AppStrings.schemeWapi,
      WifiSecurityTier.owe => AppStrings.schemeEnhancedOpen,
      // Full credit, a failure, or ungraded: never a partial-credit pass, so
      // the generic hint is only a fallback for a caller that gave no tier.
      WifiSecurityTier.unknown ||
      WifiSecurityTier.open ||
      WifiSecurityTier.oweTransition ||
      WifiSecurityTier.wep ||
      WifiSecurityTier.wpa ||
      WifiSecurityTier.wpa3 ||
      WifiSecurityTier.personal ||
      WifiSecurityTier.enterprise ||
      WifiSecurityTier.enterprise192 ||
      null =>
        null,
    };
    return scheme == null
        ? AppStrings.checkPartialCreditHint
        : AppStrings.checkPartialCreditHintFor(scheme);
  }

  /// Display label for a kind, from the shared string table rather than from
  /// the raw name the data layer emitted.
  static String nameOf(SecurityCheckKind kind) => switch (kind) {
        SecurityCheckKind.encryption => AppStrings.reportCheckEncryption,
        SecurityCheckKind.evilTwin => AppStrings.reportCheckEvilTwin,
        SecurityCheckKind.captivePortal => AppStrings.reportCheckCaptivePortal,
        SecurityCheckKind.dns => AppStrings.reportCheckDns,
        SecurityCheckKind.tls => AppStrings.reportCheckTls,
        SecurityCheckKind.latency => AppStrings.reportCheckLatency,
        SecurityCheckKind.vpn => AppStrings.reportCheckVpn,
        SecurityCheckKind.proxy => AppStrings.reportCheckProxy,
        SecurityCheckKind.httpsDowngrade =>
          AppStrings.reportCheckHttpsDowngrade,
      };

  static IconData _iconFor(SecurityCheckKind kind) => switch (kind) {
        SecurityCheckKind.encryption => Icons.lock_rounded,
        SecurityCheckKind.evilTwin => Icons.content_copy_rounded,
        SecurityCheckKind.captivePortal => Icons.alt_route_rounded,
        SecurityCheckKind.dns => Icons.dns_rounded,
        SecurityCheckKind.tls => Icons.verified_user_rounded,
        SecurityCheckKind.latency => Icons.speed_rounded,
        SecurityCheckKind.vpn => Icons.vpn_lock_rounded,
        SecurityCheckKind.proxy => Icons.swap_horiz_rounded,
        SecurityCheckKind.httpsDowngrade => Icons.no_encryption_rounded,
      };

  /// The advice for a finding of [kind]. Evil twin gets one version per
  /// severity: only a critical finding — an open lookalike — warrants
  /// "disconnect", while a warning is something mesh systems and extenders
  /// also produce, and telling their owners to leave their own network
  /// would be wrong.
  static String _fixFor(SecurityCheckKind kind, CheckTone tone) =>
      switch (kind) {
        SecurityCheckKind.encryption => AppStrings.reportFixEncryption,
        SecurityCheckKind.evilTwin => tone == CheckTone.critical
            ? AppStrings.reportFixEvilTwin
            : AppStrings.reportFixEvilTwinSuspicious,
        SecurityCheckKind.captivePortal => AppStrings.reportFixCaptivePortal,
        SecurityCheckKind.dns => AppStrings.reportFixDns,
        SecurityCheckKind.tls => AppStrings.reportFixTls,
        SecurityCheckKind.latency => AppStrings.reportFixLatency,
        SecurityCheckKind.vpn => AppStrings.reportFixVpn,
        SecurityCheckKind.proxy => AppStrings.reportFixProxy,
        SecurityCheckKind.httpsDowngrade => AppStrings.reportFixHttpsDowngrade,
      };
}
