import 'package:flutter/material.dart';

import '../../../core/constants/app_strings.dart';
import '../../wifi_scan/domain/entities/security_check.dart';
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

  /// Average of the completed TCP-handshake samples. Latency check only, and
  /// null when nothing completed — "unreachable", not "fast".
  final int? latencyMs;
  final int? minLatencyMs;
  final int? jitterMs;

  factory CheckDisplayInfo.fromCheck(SecurityCheck check) {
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
      latencyMs: check.latencyMs,
      minLatencyMs: check.minLatencyMs,
      jitterMs: check.jitterMs,
    );
  }

  bool get passed => status == SecurityCheckStatus.passed;
  bool get failed => status == SecurityCheckStatus.failed;
  bool get unavailable => status == SecurityCheckStatus.unavailable;
  bool get informational => status == SecurityCheckStatus.informational;

  /// A pass that earned less than its full weight — encrypted, but not with
  /// the strongest scheme this access point could have used.
  bool get isPartialCredit => passed && credit != null && credit! < 1.0;

  /// True when the network itself stopped the probe, which is scored as zero
  /// rather than excluded.
  bool get blockedByNetwork =>
      unavailable && cause == UnavailableCause.network;

  /// True when the latency probe completed at least one sample, so the
  /// measured milliseconds exist and are worth printing as a number.
  bool get hasLatencyNumbers =>
      latencyMs != null && minLatencyMs != null && jitterMs != null;

  /// The badge under the detail text. Five real outcomes: a full pass, a pass
  /// that earned part of its weight, a measured failure, a probe that could
  /// not run, and a readout that is not a verdict at all.
  String get statusLabel => switch (status) {
        SecurityCheckStatus.passed =>
          isPartialCredit ? AppStrings.checkPartialCredit : AppStrings.checkPassed,
        SecurityCheckStatus.failed => AppStrings.checkFailed,
        SecurityCheckStatus.unavailable => AppStrings.checkUnavailable,
        SecurityCheckStatus.informational => switch (present) {
            true => AppStrings.checkInUse,
            false => AppStrings.checkNotInUse,
            null => AppStrings.checkStateUnknown,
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
    if (unavailable) {
      return blockedByNetwork
          ? AppStrings.scoreBlocked(weight)
          : AppStrings.scoreExcluded;
    }
    return AppStrings.scoreEarned(earnedPoints, weight);
  }

  /// What the finding means and what to do about it, or null when there is
  /// nothing to act on. A failure gets the advice for its own kind; a check
  /// that could not run says whether it was excluded or counted as zero; a
  /// readout gets its advice only when it confirmed an absence.
  String? get guidance => switch (status) {
        SecurityCheckStatus.passed =>
          isPartialCredit ? AppStrings.checkPartialCreditHint : null,
        SecurityCheckStatus.failed => _fixFor(kind),
        SecurityCheckStatus.unavailable => blockedByNetwork
            ? AppStrings.checkBlockedHint
            : AppStrings.checkUnavailableHint,
        SecurityCheckStatus.informational =>
          present == false ? _fixFor(kind) : null,
      };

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
      };

  static String _fixFor(SecurityCheckKind kind) => switch (kind) {
        SecurityCheckKind.encryption => AppStrings.reportFixEncryption,
        SecurityCheckKind.evilTwin => AppStrings.reportFixEvilTwin,
        SecurityCheckKind.captivePortal => AppStrings.reportFixCaptivePortal,
        SecurityCheckKind.dns => AppStrings.reportFixDns,
        SecurityCheckKind.tls => AppStrings.reportFixTls,
        SecurityCheckKind.latency => AppStrings.reportFixLatency,
        SecurityCheckKind.vpn => AppStrings.reportFixVpn,
        SecurityCheckKind.proxy => AppStrings.reportFixProxy,
      };
}
