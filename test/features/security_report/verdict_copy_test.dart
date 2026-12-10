import 'package:checkmywifi/core/constants/app_colors.dart';
import 'package:checkmywifi/core/constants/app_strings.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_check.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_verdict.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/domain/usecases/evaluate_security_verdict.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/verdict_copy.dart';
import 'package:flutter_test/flutter_test.dart';

const _portal = VerdictReason(VerdictReasonCode.captivePortal,
    VerdictTone.warning, kind: SecurityCheckKind.captivePortal);
const _proxy = VerdictReason(VerdictReasonCode.proxyInUse, VerdictTone.warning,
    kind: SecurityCheckKind.proxy);
const _blocked =
    VerdictReason(VerdictReasonCode.checksBlocked, VerdictTone.unknown);
const _offWifi =
    VerdictReason(VerdictReasonCode.checksOffWifi, VerdictTone.unknown);
const _needsPermission = VerdictReason(
    VerdictReasonCode.encryptionNeedsPermission, VerdictTone.unknown,
    kind: SecurityCheckKind.encryption);
const _open = VerdictReason(VerdictReasonCode.openNetwork, VerdictTone.critical,
    kind: SecurityCheckKind.encryption);
const _vpn = VerdictReason(VerdictReasonCode.vpnActive, VerdictTone.positive,
    kind: SecurityCheckKind.vpn);
const _throughVpn = VerdictReason(
    VerdictReasonCode.checksThroughVpn, VerdictTone.unknown,
    kind: SecurityCheckKind.vpn);
const _mayUseVpn = VerdictReason(
    VerdictReasonCode.checksMayUseVpn, VerdictTone.unknown,
    kind: SecurityCheckKind.vpn);
const _clock = VerdictReason(
    VerdictReasonCode.deviceClockWrong, VerdictTone.unknown,
    kind: SecurityCheckKind.tls);
const _dnsUntested = VerdictReason(
    VerdictReasonCode.dnsThroughPrivateDns, VerdictTone.unknown,
    kind: SecurityCheckKind.dns);
const _unreadable = VerdictReason(
    VerdictReasonCode.encryptionUnreadable, VerdictTone.unknown,
    kind: SecurityCheckKind.encryption);

/// Every sentence that can stand under the "Unconfirmed" headline, and the
/// onboarding line that explains the level.
const _inconclusiveSentences = {
  'verdictInconclusiveBody': AppStrings.verdictInconclusiveBody,
  'verdictInconclusiveWarningsBody': AppStrings.verdictInconclusiveWarningsBody,
  'verdictInconclusivePortalBody': AppStrings.verdictInconclusivePortalBody,
  'verdictInconclusiveOffWifiBody': AppStrings.verdictInconclusiveOffWifiBody,
  'verdictInconclusiveMayUseVpnBody':
      AppStrings.verdictInconclusiveMayUseVpnBody,
  'verdictInconclusiveClockBody': AppStrings.verdictInconclusiveClockBody,
  'verdictInconclusivePrivateDnsBody':
      AppStrings.verdictInconclusivePrivateDnsBody,
  'verdictInconclusiveMeaning': AppStrings.verdictInconclusiveMeaning,
};

SecurityCheck _check(SecurityCheckKind kind, SecurityCheckStatus status,
        {FindingSeverity? severity, UnavailableCause? cause, bool? present}) =>
    SecurityCheck(
      kind: kind,
      name: kind.name,
      status: status,
      detail: 'detail',
      severity: severity,
      cause: cause,
      present: present,
      credit: kind == SecurityCheckKind.encryption ? 1.0 : null,
    );

void main() {
  group('VerdictCopy.bodyFor', () {
    for (final (label, level, reasons, expected) in [
      ('secure', VerdictLevel.secure, <VerdictReason>[],
          AppStrings.verdictSecureBody),
      ('secure with a VPN whose path was not used', VerdictLevel.secure,
          [_vpn], AppStrings.verdictSecureBody),
      ('caution', VerdictLevel.caution, [_proxy], AppStrings.verdictCautionBody),
      ('not secure', VerdictLevel.notSecure, [_open],
          AppStrings.verdictNotSecureBody),
      ('not secure, checks through the VPN', VerdictLevel.notSecure,
          [_open, _throughVpn, _vpn], AppStrings.verdictNotSecureBody),
      ('inconclusive behind a portal', VerdictLevel.inconclusive, [_portal],
          AppStrings.verdictInconclusivePortalBody),
      ('inconclusive behind a portal, with a warning',
          VerdictLevel.inconclusive, [_proxy, _portal],
          AppStrings.verdictInconclusivePortalBody),
      ('inconclusive with a warning', VerdictLevel.inconclusive,
          [_proxy, _blocked], AppStrings.verdictInconclusiveWarningsBody),
      ('inconclusive, a probe blocked', VerdictLevel.inconclusive, [_blocked],
          AppStrings.verdictInconclusiveBody),
      ('inconclusive, checks off this Wi-Fi', VerdictLevel.inconclusive,
          [_offWifi], AppStrings.verdictInconclusiveOffWifiBody),
      ('inconclusive, checks through the VPN', VerdictLevel.inconclusive,
          [_throughVpn, _vpn], AppStrings.verdictInconclusiveOffWifiBody),
      ('inconclusive, checks through the VPN, with a warning',
          VerdictLevel.inconclusive, [_proxy, _throughVpn, _vpn],
          AppStrings.verdictInconclusiveOffWifiBody),
      // The system reported the portal; the checks never met it, so the
      // portal sentence would be wrong.
      ('inconclusive, a reported portal, checks off this Wi-Fi',
          VerdictLevel.inconclusive, [_portal, _offWifi],
          AppStrings.verdictInconclusiveOffWifiBody),
      ('inconclusive, permission missing, VPN on', VerdictLevel.inconclusive,
          [_needsPermission, _vpn], AppStrings.verdictInconclusiveBody),
      ('inconclusive, encryption unreadable', VerdictLevel.inconclusive,
          [_unreadable], AppStrings.verdictInconclusiveBody),
      // The route went unread with a VPN on: the checks may or may not have
      // used this Wi-Fi, so neither the off-path nor the portal sentence is
      // known to be true.
      ('inconclusive, checks may have gone through the VPN',
          VerdictLevel.inconclusive, [_mayUseVpn, _vpn],
          AppStrings.verdictInconclusiveMayUseVpnBody),
      ('inconclusive, checks may have gone through the VPN, with a warning',
          VerdictLevel.inconclusive, [_proxy, _mayUseVpn, _vpn],
          AppStrings.verdictInconclusiveMayUseVpnBody),
      ('inconclusive, checks may have gone through the VPN, a portal',
          VerdictLevel.inconclusive, [_portal, _mayUseVpn, _vpn],
          AppStrings.verdictInconclusiveMayUseVpnBody),
      ('inconclusive, checks may have gone through the VPN, certificates out '
          'of date', VerdictLevel.inconclusive, [_clock, _mayUseVpn, _vpn],
          AppStrings.verdictInconclusiveMayUseVpnBody),
      ('inconclusive, checks off this Wi-Fi and may have gone through the VPN',
          VerdictLevel.inconclusive, [_offWifi, _mayUseVpn, _vpn],
          AppStrings.verdictInconclusiveOffWifiBody),
      // The certificate check ran, and the dates may be fakes.
      ('inconclusive, certificates out of date', VerdictLevel.inconclusive,
          [_clock], AppStrings.verdictInconclusiveClockBody),
      ('inconclusive, certificates out of date, with a warning',
          VerdictLevel.inconclusive, [_proxy, _clock],
          AppStrings.verdictInconclusiveClockBody),
      ('inconclusive, certificates out of date, a probe blocked',
          VerdictLevel.inconclusive, [_clock, _blocked],
          AppStrings.verdictInconclusiveClockBody),
      ('inconclusive, certificates out of date, this network\'s DNS untested',
          VerdictLevel.inconclusive, [_clock, _dnsUntested],
          AppStrings.verdictInconclusiveClockBody),
      ('inconclusive, certificates out of date, checks off this Wi-Fi',
          VerdictLevel.inconclusive, [_clock, _offWifi],
          AppStrings.verdictInconclusiveOffWifiBody),
      // Strict Private DNS: the DNS check ran, against the user's provider.
      ('inconclusive, only this network\'s DNS untested',
          VerdictLevel.inconclusive, [_dnsUntested],
          AppStrings.verdictInconclusivePrivateDnsBody),
      ('inconclusive, only this network\'s DNS untested, VPN on',
          VerdictLevel.inconclusive, [_dnsUntested, _vpn],
          AppStrings.verdictInconclusivePrivateDnsBody),
      ('inconclusive, this network\'s DNS untested, with a warning',
          VerdictLevel.inconclusive, [_proxy, _dnsUntested],
          AppStrings.verdictInconclusiveWarningsBody),
      ('inconclusive, this network\'s DNS untested, a probe blocked',
          VerdictLevel.inconclusive, [_dnsUntested, _blocked],
          AppStrings.verdictInconclusiveBody),
      ('inconclusive, this network\'s DNS untested, permission missing',
          VerdictLevel.inconclusive, [_needsPermission, _dnsUntested],
          AppStrings.verdictInconclusiveBody),
    ]) {
      test(label, () {
        expect(
          VerdictCopy.bodyFor(SecurityVerdict(level: level, reasons: reasons)),
          expected,
        );
      });
    }

    // Each of these can stand beside a warning, and the clock one beside
    // certificates that may be fakes.
    test('never says "nothing alarming" where something may have been found',
        () {
      for (final text in [
        AppStrings.verdictInconclusiveWarningsBody,
        AppStrings.verdictInconclusivePortalBody,
        AppStrings.verdictInconclusiveOffWifiBody,
        AppStrings.verdictInconclusiveMayUseVpnBody,
        AppStrings.verdictInconclusiveClockBody,
      ]) {
        expect(text, isNot(contains('Nothing alarming')));
      }
    });

    // Each of them can be chosen for a check that did run: behind a portal,
    // over another path or perhaps through the VPN, against the user's own
    // DNS provider, with certificate dates that did not fit the clock, or as
    // a readout. None of them may say a check could not run.
    for (final MapEntry(key: name, value: text)
        in _inconclusiveSentences.entries) {
      test('$name does not say a check could not run', () {
        expect(text, isNot(contains('could not run')));
      });
    }

    test('the out-of-date certificate sentence warns instead of reassuring',
        () {
      expect(AppStrings.verdictInconclusiveClockBody, contains('clock'));
      expect(AppStrings.verdictInconclusiveClockBody,
          contains('cannot be trusted'));
    });

    test('the maybe-through-the-VPN sentence says "may", not "did not"', () {
      expect(AppStrings.verdictInconclusiveMayUseVpnBody, contains('may'));
      expect(AppStrings.verdictInconclusiveMayUseVpnBody,
          isNot(contains('did not')));
    });

    // The engine and the copy together, for the cases the sentences exist
    // for.
    SecurityVerdict evaluate(
      List<SecurityCheck> overrides, {
      ProbePath? probePath = ProbePath.wifi,
      WifiSecurityTier tier = WifiSecurityTier.wpa3,
      bool? privateDnsActive,
      String? privateDnsServer,
    }) {
      final base = [
        _check(SecurityCheckKind.encryption, SecurityCheckStatus.passed),
        _check(SecurityCheckKind.evilTwin, SecurityCheckStatus.passed),
        _check(SecurityCheckKind.captivePortal, SecurityCheckStatus.passed),
        _check(SecurityCheckKind.dns, SecurityCheckStatus.passed),
        _check(SecurityCheckKind.tls, SecurityCheckStatus.passed),
        _check(SecurityCheckKind.vpn, SecurityCheckStatus.informational,
            present: false),
        _check(SecurityCheckKind.proxy, SecurityCheckStatus.informational,
            present: false),
      ];
      final checks = [
        for (final c in base)
          overrides.firstWhere((o) => o.kind == c.kind, orElse: () => c),
      ];
      return EvaluateSecurityVerdict.evaluate(
        checks: checks,
        wifiInfo: WifiInfo(
          securityTier: tier,
          probePath: probePath,
          privateDnsActive: privateDnsActive,
          privateDnsServer: privateDnsServer,
        ),
      );
    }

    test('a hotel portal reads as "sign-in page in the way"', () {
      final verdict = evaluate([
        _check(SecurityCheckKind.captivePortal, SecurityCheckStatus.failed,
            severity: FindingSeverity.warning),
        _check(SecurityCheckKind.tls, SecurityCheckStatus.failed,
            severity: FindingSeverity.critical),
      ]);

      expect(VerdictCopy.bodyFor(verdict),
          AppStrings.verdictInconclusivePortalBody);
    });

    test('a proxy plus a blocked probe does not read "nothing alarming"', () {
      final verdict = evaluate([
        _check(SecurityCheckKind.proxy, SecurityCheckStatus.informational,
            present: true),
        _check(SecurityCheckKind.dns, SecurityCheckStatus.unavailable,
            cause: UnavailableCause.network),
      ]);

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(VerdictCopy.bodyFor(verdict),
          AppStrings.verdictInconclusiveWarningsBody);
    });

    test('a scan through a VPN is unconfirmed and says the checks did not '
        'use this Wi-Fi', () {
      final verdict = evaluate([
        _check(SecurityCheckKind.vpn, SecurityCheckStatus.informational,
            present: true),
        for (final kind in [
          SecurityCheckKind.captivePortal,
          SecurityCheckKind.dns,
          SecurityCheckKind.tls,
        ])
          _check(kind, SecurityCheckStatus.unavailable,
              cause: UnavailableCause.notOverWifi),
      ], probePath: ProbePath.vpn);

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(VerdictCopy.bodyFor(verdict),
          AppStrings.verdictInconclusiveOffWifiBody);
    });

    test('out-of-date certificates read as not to be trusted yet, not '
        '"nothing alarming"', () {
      final verdict = evaluate([
        _check(SecurityCheckKind.tls, SecurityCheckStatus.unavailable,
            cause: UnavailableCause.device),
      ]);

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(verdict.has(VerdictReasonCode.deviceClockWrong), true);
      expect(VerdictCopy.bodyFor(verdict),
          AppStrings.verdictInconclusiveClockBody);
    });

    test('strict Private DNS says this network\'s DNS was not tested', () {
      final verdict = evaluate([
        _check(SecurityCheckKind.dns, SecurityCheckStatus.unavailable,
            cause: UnavailableCause.device),
      ], privateDnsActive: true, privateDnsServer: 'dns.example');

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(VerdictCopy.bodyFor(verdict),
          AppStrings.verdictInconclusivePrivateDnsBody);
    });

    test('a VPN with the route unread is unconfirmed and says the checks may '
        'have gone through it', () {
      final verdict = evaluate([
        _check(SecurityCheckKind.vpn, SecurityCheckStatus.informational,
            present: true),
      ], probePath: null);

      expect(verdict.level, VerdictLevel.inconclusive);
      expect(VerdictCopy.bodyFor(verdict),
          AppStrings.verdictInconclusiveMayUseVpnBody);
    });

    // A new scan cannot lift "not secure", so advice to turn a protection
    // off and scan again would only remove it.
    final vpnOn = _check(SecurityCheckKind.vpn,
        SecurityCheckStatus.informational,
        present: true);
    final openLink = _check(
        SecurityCheckKind.encryption, SecurityCheckStatus.failed,
        severity: FindingSeverity.critical);
    final evilTwin = _check(
        SecurityCheckKind.evilTwin, SecurityCheckStatus.failed,
        severity: FindingSeverity.critical);
    final dnsToProvider = _check(
        SecurityCheckKind.dns, SecurityCheckStatus.unavailable,
        cause: UnavailableCause.device);
    final notOverWifi = [
      for (final kind in [
        SecurityCheckKind.captivePortal,
        SecurityCheckKind.dns,
        SecurityCheckKind.tls,
      ])
        _check(kind, SecurityCheckStatus.unavailable,
            cause: UnavailableCause.notOverWifi),
    ];
    for (final (label, verdict) in [
      ('an open link on the VPN path',
          () => evaluate([openLink, vpnOn, ...notOverWifi],
              probePath: ProbePath.vpn, tier: WifiSecurityTier.open)),
      ('an evil twin on the VPN path',
          () => evaluate([evilTwin, vpnOn, ...notOverWifi],
              probePath: ProbePath.vpn)),
      ('an open link with the route unread and a VPN on',
          () => evaluate([openLink, vpnOn],
              probePath: null, tier: WifiSecurityTier.open)),
      ('an open link with strict Private DNS',
          () => evaluate([openLink, dnsToProvider],
              tier: WifiSecurityTier.open,
              privateDnsActive: true,
              privateDnsServer: 'dns.example')),
      ('an evil twin with strict Private DNS',
          () => evaluate([evilTwin, dnsToProvider],
              privateDnsActive: true, privateDnsServer: 'dns.example')),
    ]) {
      test('$label: not secure, and no line says to turn something off and '
          'scan again', () {
        final v = verdict();

        expect(v.level, VerdictLevel.notSecure);
        for (final reason in v.reasons) {
          final (_, advice) = VerdictCopy.reason(reason.code);
          expect(advice, isNot(contains('off and scan again')),
              reason: reason.code.name);
        }
      });
    }
  });

  group('VerdictCopy.reason', () {
    String advice(VerdictReasonCode code) => VerdictCopy.reason(code).$2;

    // With no version reported, legacy WPA is not ruled out.
    test('the version lines never promise WPA2 or WPA3', () {
      for (final code in [
        VerdictReasonCode.personalVersionUndisclosed,
        VerdictReasonCode.enterpriseVersionUndisclosed,
      ]) {
        expect(advice(code), isNot(contains('WPA2 or WPA3')), reason: code.name);
        expect(advice(code), contains('not ruled out'), reason: code.name);
      }
    });

    test('the 802.1X version line mentions neither a password nor a router',
        () {
      final text =
          advice(VerdictReasonCode.enterpriseVersionUndisclosed).toLowerCase();

      expect(text, isNot(contains('password')));
      expect(text, isNot(contains('router')));
    });

    // The certificate dates come from the network, so an interceptor's
    // expired fakes look the same as a wrong clock.
    test('the certificate-date line does not blame the phone alone', () {
      final (title, fix) =
          VerdictCopy.reason(VerdictReasonCode.deviceClockWrong);

      expect(title, isNot(contains('clock is wrong')));
      expect(fix, contains('clock'));
      expect(fix, contains('fake certificates'));
    });

    // An answer that points to a device on the local network lands here
    // too, so the line cannot assume a filter.
    test('the DNS tampering line names an attacker as well as a filter', () {
      final text = advice(VerdictReasonCode.dnsTampering);

      expect(text, contains('Filters'));
      expect(text, contains('attacking'));
      expect(text, isNot(contains('common')));
    });

    // iPhones see this line too, and Private DNS is an Android setting.
    test('the DNS tampering line advises encrypted DNS on any phone, naming '
        'Private DNS as the Android setting', () {
      final text = advice(VerdictReasonCode.dnsTampering);

      expect(text, contains('encrypted DNS'));
      expect(text, contains('Private DNS on Android'));
      expect(text, isNot(contains('set Private DNS')));
    });

    // On Android the sign-in page result can come from the Wi-Fi's own
    // flags, not from a probe through the VPN, so the line names no check.
    test('the VPN path line names no check, only those that went through '
        'the VPN', () {
      final text = advice(VerdictReasonCode.checksThroughVpn);

      expect(text, isNot(contains('sign-in')));
      expect(text, contains('went through your VPN'));
      expect(text, contains('Turn the VPN off and scan again'));
    });

    // The route went unread, so nothing says the checks used the VPN.
    test('the maybe-through-the-VPN line says "may have", never that the '
        'checks went through the VPN', () {
      final (title, fix) =
          VerdictCopy.reason(VerdictReasonCode.checksMayUseVpn);

      expect(title, contains('may have'));
      expect(fix, contains('may have'));
      expect(fix, isNot(contains('went through your VPN')));
      expect(fix, contains('Turn the VPN off and scan again'));
    });

    // Automatic mode still sends lookups to this network's DNS server.
    test('the automatic Private DNS line does not say the network cannot '
        'read lookups', () {
      expect(advice(VerdictReasonCode.privateDns),
          isNot(contains('this network cannot read')));
    });
  });

  group('VerdictCopy.checkToneColor', () {
    for (final (tone, color) in [
      (CheckTone.good, AppColors.safeGreen),
      (CheckTone.partial, AppColors.safeGreen),
      (CheckTone.caution, AppColors.riskyAmber),
      (CheckTone.critical, AppColors.dangerRed),
      (CheckTone.neutral, AppColors.textSecondary),
    ]) {
      test('$tone', () => expect(VerdictCopy.checkToneColor(tone), color));
    }

    test('covers every tone', () {
      for (final tone in CheckTone.values) {
        expect(() => VerdictCopy.checkToneColor(tone), returnsNormally);
      }
    });
  });

  group('VerdictCopy levels', () {
    test('each level has its own chip, meaning and colour', () {
      final chips = VerdictLevel.values.map(VerdictCopy.chip).toSet();
      final meanings = VerdictLevel.values.map(VerdictCopy.meaning).toSet();
      final colors = VerdictLevel.values.map(VerdictCopy.color).toSet();

      expect(chips, hasLength(VerdictLevel.values.length));
      expect(meanings, hasLength(VerdictLevel.values.length));
      expect(colors, hasLength(VerdictLevel.values.length));
    });

    test('the chips are the four answers, not score bands', () {
      expect(VerdictLevel.values.map(VerdictCopy.chip),
          ['Secure', 'Caution', 'Not secure', 'Unconfirmed']);
    });

    test('inconclusive is never green', () {
      expect(VerdictCopy.color(VerdictLevel.inconclusive),
          isNot(AppColors.safeGreen));
    });

    test('every reason code has a title and advice', () {
      for (final code in VerdictReasonCode.values) {
        final (title, advice) = VerdictCopy.reason(code);
        expect(title, isNotEmpty, reason: code.name);
        expect(advice, isNotEmpty, reason: code.name);
      }
    });
  });
}
