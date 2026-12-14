import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_strings.dart';
import '../domain/entities/security_verdict.dart';

/// Every word and colour the verdict is shown with, in one place, so the
/// dashboard, the report and the history list can never disagree about what
/// "not secure" looks like.
abstract final class VerdictCopy {
  static String title(VerdictLevel level) => switch (level) {
        VerdictLevel.secure => AppStrings.verdictSecureTitle,
        VerdictLevel.caution => AppStrings.verdictCautionTitle,
        VerdictLevel.notSecure => AppStrings.verdictNotSecureTitle,
        VerdictLevel.inconclusive => AppStrings.verdictInconclusiveTitle,
      };

  static String chip(VerdictLevel level) => switch (level) {
        VerdictLevel.secure => AppStrings.verdictSecureChip,
        VerdictLevel.caution => AppStrings.verdictCautionChip,
        VerdictLevel.notSecure => AppStrings.verdictNotSecureChip,
        VerdictLevel.inconclusive => AppStrings.verdictInconclusiveChip,
      };

  /// The sentence under the headline, chosen from the whole verdict rather
  /// than from its level alone, because one level covers situations that a
  /// single sentence would misdescribe:
  ///
  /// - inconclusive because the path checks went through a VPN or over
  ///   another network: they ran, just not over this Wi-Fi, so "a check
  ///   could not run" would be wrong. This comes first, because the portal
  ///   sentence would then be wrong too: the checks did not meet the portal;
  ///   the system reported it;
  /// - inconclusive because a VPN was on while the route went unread: the
  ///   checks may have gone through it, so the sentence says "may", and for
  ///   the same reason it comes before the portal one;
  /// - inconclusive behind a sign-in page: the portal check ran and found
  ///   the portal, so "a check could not run" would be wrong;
  /// - inconclusive because certificate dates did not fit the clock: the
  ///   check ran, and the certificates may be fakes, so "nothing alarming"
  ///   would be untrue. It outranks the warnings sentence, which would be
  ///   true here too but says less;
  /// - inconclusive with warnings: something was found, so "nothing
  ///   alarming was found" would be untrue;
  /// - inconclusive only because strict Private DNS sent the DNS check to
  ///   the user's own provider: the check ran, so the sentence names what
  ///   went untested.
  ///
  /// There is deliberately no level-only version: a screen that kept only
  /// the level cannot know which of these sentences is true.
  static String bodyFor(SecurityVerdict verdict) => switch (verdict.level) {
        VerdictLevel.secure => AppStrings.verdictSecureBody,
        VerdictLevel.caution => AppStrings.verdictCautionBody,
        VerdictLevel.notSecure => AppStrings.verdictNotSecureBody,
        VerdictLevel.inconclusive => _inconclusiveBodyFor(verdict),
      };

  static String _inconclusiveBodyFor(SecurityVerdict verdict) {
    if (verdict.has(VerdictReasonCode.checksThroughVpn) ||
        verdict.has(VerdictReasonCode.checksOffWifi)) {
      return AppStrings.verdictInconclusiveOffWifiBody;
    }
    if (verdict.has(VerdictReasonCode.checksMayUseVpn)) {
      return AppStrings.verdictInconclusiveMayUseVpnBody;
    }
    if (verdict.has(VerdictReasonCode.captivePortal)) {
      return AppStrings.verdictInconclusivePortalBody;
    }
    if (verdict.has(VerdictReasonCode.deviceClockWrong)) {
      return AppStrings.verdictInconclusiveClockBody;
    }
    if (verdict.reasons.any((r) => r.tone == VerdictTone.warning)) {
      return AppStrings.verdictInconclusiveWarningsBody;
    }
    final unknowns =
        verdict.reasons.where((r) => r.tone == VerdictTone.unknown);
    if (unknowns.isNotEmpty &&
        unknowns.every(
            (r) => r.code == VerdictReasonCode.dnsThroughPrivateDns)) {
      return AppStrings.verdictInconclusivePrivateDnsBody;
    }
    return AppStrings.verdictInconclusiveBody;
  }

  /// What each level means, in one line, for the onboarding key that teaches
  /// the four answers before any scan has run.
  static String meaning(VerdictLevel level) => switch (level) {
        VerdictLevel.secure => AppStrings.verdictSecureMeaning,
        VerdictLevel.caution => AppStrings.verdictCautionMeaning,
        VerdictLevel.notSecure => AppStrings.verdictNotSecureMeaning,
        VerdictLevel.inconclusive => AppStrings.verdictInconclusiveMeaning,
      };

  /// Inconclusive is blue-grey, never green: not knowing is not safe.
  static Color color(VerdictLevel level) => switch (level) {
        VerdictLevel.secure => AppColors.safeGreen,
        VerdictLevel.caution => AppColors.riskyAmber,
        VerdictLevel.notSecure => AppColors.dangerRed,
        VerdictLevel.inconclusive => AppColors.primaryLight,
      };

  static IconData icon(VerdictLevel level) => switch (level) {
        VerdictLevel.secure => Icons.verified_user_rounded,
        VerdictLevel.caution => Icons.shield_outlined,
        VerdictLevel.notSecure => Icons.gpp_bad_rounded,
        VerdictLevel.inconclusive => Icons.help_outline_rounded,
      };

  static Color toneColor(VerdictTone tone) => switch (tone) {
        VerdictTone.critical => AppColors.dangerRed,
        VerdictTone.warning => AppColors.riskyAmber,
        VerdictTone.unknown => AppColors.primaryLight,
        VerdictTone.positive => AppColors.safeGreen,
        VerdictTone.info => AppColors.textSecondary,
      };

  static IconData toneIcon(VerdictTone tone) => switch (tone) {
        VerdictTone.critical => Icons.error_rounded,
        VerdictTone.warning => Icons.warning_amber_rounded,
        VerdictTone.unknown => Icons.help_outline_rounded,
        VerdictTone.positive => Icons.check_circle_rounded,
        VerdictTone.info => Icons.info_outline_rounded,
      };

  /// The colour of a single check, from the tone the verdict gives it
  /// ([SecurityVerdict.toneOf]). The report's cards and the dashboard's lines
  /// and tiles all use it, so a warning is amber everywhere and red is kept
  /// for what makes the network not secure. A partial-credit pass the verdict
  /// holds nothing against stays green: its shortfall is in points, which is
  /// the score's business, and amber is the colour of "use with caution".
  static Color checkToneColor(CheckTone tone) => switch (tone) {
        CheckTone.good || CheckTone.partial => AppColors.safeGreen,
        CheckTone.caution => AppColors.riskyAmber,
        CheckTone.critical => AppColors.dangerRed,
        CheckTone.neutral => AppColors.textSecondary,
      };

  /// One short title and one sentence of advice per reason.
  static (String title, String advice) reason(VerdictReasonCode code) =>
      switch (code) {
        VerdictReasonCode.openNetwork => (
            AppStrings.reasonOpenNetwork,
            AppStrings.reasonOpenNetworkFix,
          ),
        VerdictReasonCode.wepEncryption => (
            AppStrings.reasonWep,
            AppStrings.reasonWepFix,
          ),
        VerdictReasonCode.tlsIntercepted => (
            AppStrings.reasonTlsIntercepted,
            AppStrings.reasonTlsInterceptedFix,
          ),
        VerdictReasonCode.dnsRedirected => (
            AppStrings.reasonDnsRedirected,
            AppStrings.reasonDnsRedirectedFix,
          ),
        VerdictReasonCode.evilTwin => (
            AppStrings.reasonEvilTwin,
            AppStrings.reasonEvilTwinFix,
          ),
        VerdictReasonCode.wpaTkipEncryption => (
            AppStrings.reasonWpaTkip,
            AppStrings.reasonWpaTkipFix,
          ),
        VerdictReasonCode.enhancedOpen => (
            AppStrings.reasonEnhancedOpen,
            AppStrings.reasonEnhancedOpenFix,
          ),
        VerdictReasonCode.dnsTampering => (
            AppStrings.reasonDnsTampering,
            AppStrings.reasonDnsTamperingFix,
          ),
        VerdictReasonCode.evilTwinSuspicious => (
            AppStrings.reasonEvilTwinSuspicious,
            AppStrings.reasonEvilTwinSuspiciousFix,
          ),
        VerdictReasonCode.proxyInUse => (
            AppStrings.reasonProxyInUse,
            AppStrings.reasonProxyInUseFix,
          ),
        VerdictReasonCode.httpsDowngrade => (
            AppStrings.reasonHttpsDowngrade,
            AppStrings.reasonHttpsDowngradeFix,
          ),
        VerdictReasonCode.captivePortal => (
            AppStrings.reasonCaptivePortal,
            AppStrings.reasonCaptivePortalFix,
          ),
        VerdictReasonCode.encryptionNeedsPermission => (
            AppStrings.reasonEncryptionNeedsPermission,
            AppStrings.reasonEncryptionNeedsPermissionFix,
          ),
        VerdictReasonCode.encryptionUnreadable => (
            AppStrings.reasonEncryptionUnreadable,
            AppStrings.reasonEncryptionUnreadableFix,
          ),
        VerdictReasonCode.checksBlocked => (
            AppStrings.reasonChecksBlocked,
            AppStrings.reasonChecksBlockedFix,
          ),
        VerdictReasonCode.deviceClockWrong => (
            AppStrings.reasonDeviceClockWrong,
            AppStrings.reasonDeviceClockWrongFix,
          ),
        VerdictReasonCode.checksOffWifi => (
            AppStrings.reasonChecksOffWifi,
            AppStrings.reasonChecksOffWifiFix,
          ),
        VerdictReasonCode.checksThroughVpn => (
            AppStrings.reasonChecksThroughVpn,
            AppStrings.reasonChecksThroughVpnFix,
          ),
        VerdictReasonCode.checksMayUseVpn => (
            AppStrings.reasonChecksMayUseVpn,
            AppStrings.reasonChecksMayUseVpnFix,
          ),
        VerdictReasonCode.dnsThroughPrivateDns => (
            AppStrings.reasonDnsThroughPrivateDns,
            AppStrings.reasonDnsThroughPrivateDnsFix,
          ),
        VerdictReasonCode.vpnActive => (
            AppStrings.reasonVpnActive,
            AppStrings.reasonVpnActiveFix,
          ),
        VerdictReasonCode.privateDns => (
            AppStrings.reasonPrivateDns,
            AppStrings.reasonPrivateDnsFix,
          ),
        VerdictReasonCode.personalVersionUndisclosed => (
            AppStrings.reasonVersionUndisclosed,
            AppStrings.reasonPersonalVersionUndisclosedFix,
          ),
        VerdictReasonCode.enterpriseVersionUndisclosed => (
            AppStrings.reasonVersionUndisclosed,
            AppStrings.reasonEnterpriseVersionUndisclosedFix,
          ),
        VerdictReasonCode.wpsAdvertised => (
            AppStrings.reasonWps,
            AppStrings.reasonWpsFix,
          ),
      };
}
