import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/domain/security_resolver.dart';
import 'package:checkmywifi/features/wifi_scan/domain/wifi_capability_parser.dart';
import 'package:flutter_test/flutter_test.dart';

CapabilityParse _ad(String capabilities, {int? sdkInt}) =>
    WifiCapabilityParser.parse(capabilities, sdkInt: sdkInt);

// Real capabilities strings, as Android prints them.
const _wpa2 = '[WPA2-PSK-CCMP][RSN-PSK-CCMP][ESS]';
const _wpa2Mixed =
    '[WPA-PSK-CCMP+TKIP][WPA2-PSK-CCMP+TKIP][RSN-PSK-CCMP+TKIP][ESS]';
const _wpa2TkipOnly = '[WPA2-PSK-TKIP][RSN-PSK-TKIP][ESS]';
const _wpa1 = '[WPA-PSK-TKIP][ESS]';
const _transition = '[WPA2-PSK-CCMP][RSN-PSK+SAE-CCMP][ESS][MFPC]';
const _transitionTkip =
    '[WPA2-PSK-CCMP+TKIP][RSN-PSK+SAE-CCMP+TKIP][ESS][MFPC]';
const _sae = '[RSN-SAE-CCMP][ESS][MFPR][MFPC]';
const _eap = '[WPA2-EAP/SHA1-CCMP][RSN-EAP/SHA1-CCMP][ESS]';
const _eapWpa3Transition =
    '[WPA2-EAP/SHA1+EAP/SHA256-CCMP][RSN-EAP/SHA1+EAP/SHA256-CCMP][ESS][MFPC]';
const _eapTkipOnly = '[WPA2-EAP/SHA1-TKIP][RSN-EAP/SHA1-TKIP][ESS]';
const _wpa1Eap = '[WPA-EAP-TKIP][ESS]';
const _open = '[ESS]';
const _oweOpenHalf = '[RSN-OWE_TRANSITION-CCMP][ESS]';
const _oweHiddenHalf =
    '[RSN-OWE-CCMP][RSN-OWE_TRANSITION-CCMP][ESS][MFPR][MFPC]';

void main() {
  group('SecurityResolver.fromAndroidCode', () {
    test('maps every WifiInfo.SECURITY_TYPE_* value', () {
      final expected = <int?, NegotiatedSecurity?>{
        null: null,
        -1: NegotiatedSecurity.unknown,
        0: NegotiatedSecurity.open,
        1: NegotiatedSecurity.wep,
        2: NegotiatedSecurity.psk,
        3: NegotiatedSecurity.eap,
        4: NegotiatedSecurity.sae,
        5: NegotiatedSecurity.eapSuiteB192,
        6: NegotiatedSecurity.owe,
        7: NegotiatedSecurity.wapiPsk,
        8: NegotiatedSecurity.wapiCert,
        9: NegotiatedSecurity.eapWpa3,
        10: NegotiatedSecurity.osen,
        11: NegotiatedSecurity.passpoint,
        12: NegotiatedSecurity.passpoint,
        13: NegotiatedSecurity.dpp,
        // Values newer than the table are unknown, never guessed.
        14: NegotiatedSecurity.unknown,
        99: NegotiatedSecurity.unknown,
        -2: NegotiatedSecurity.unknown,
      };
      expected.forEach((code, negotiated) {
        expect(SecurityResolver.fromAndroidCode(code), negotiated,
            reason: 'code $code');
      });
    });
  });

  group('SecurityResolver.fromIosCode', () {
    test('maps every NEHotspotNetworkSecurityType raw value', () {
      final expected = <int?, NegotiatedSecurity?>{
        null: null,
        0: NegotiatedSecurity.open,
        1: NegotiatedSecurity.wep,
        2: NegotiatedSecurity.personal,
        3: NegotiatedSecurity.enterprise,
        4: NegotiatedSecurity.unknown,
        5: NegotiatedSecurity.unknown,
        -1: NegotiatedSecurity.unknown,
      };
      expected.forEach((code, negotiated) {
        expect(SecurityResolver.fromIosCode(code), negotiated,
            reason: 'code $code');
      });
    });
  });

  group('SecurityResolver.resolve with only a negotiated code', () {
    // What each platform code grades to when no scan result was matched.
    final android = <int, (WifiSecurityTier, String)>{
      0: (WifiSecurityTier.open, 'Open — unencrypted'),
      1: (WifiSecurityTier.wep, 'WEP — broken'),
      2: (
        WifiSecurityTier.personal,
        'WPA/WPA2-Personal (version not reported)',
      ),
      3: (WifiSecurityTier.enterprise, 'WPA/WPA2-Enterprise (802.1X)'),
      4: (WifiSecurityTier.wpa3, 'WPA3-SAE'),
      5: (WifiSecurityTier.enterprise192, 'WPA3-Enterprise 192-bit'),
      6: (WifiSecurityTier.owe, 'Enhanced Open (OWE)'),
      7: (WifiSecurityTier.wapi, 'WAPI-PSK'),
      8: (WifiSecurityTier.wapi, 'WAPI-CERT'),
      9: (WifiSecurityTier.enterprise, 'WPA3-Enterprise'),
      10: (WifiSecurityTier.owe, 'OSEN (Passpoint sign-up)'),
      11: (WifiSecurityTier.enterprise, 'Passpoint (Hotspot 2.0, 802.1X)'),
      12: (WifiSecurityTier.enterprise, 'Passpoint (Hotspot 2.0, 802.1X)'),
      13: (WifiSecurityTier.wpa3, 'Wi-Fi Easy Connect (DPP)'),
    };
    android.forEach((code, want) {
      test('Android code $code', () {
        final r = SecurityResolver.resolve(
          negotiated: SecurityResolver.fromAndroidCode(code),
        );
        expect(r.tier, want.$1);
        expect(r.label, want.$2);
        expect(r.source, SecuritySource.negotiated);
        expect(r.capabilitiesRaw, isNull);
        expect(r.wps, isNull);
        expect(r.offersTkip, isNull);
        expect(r.pmf, PmfState.unknown);
      });
    });

    test('Android code -1 is unknown', () {
      final r = SecurityResolver.resolve(
        negotiated: SecurityResolver.fromAndroidCode(-1),
      );
      expect(r.isUnknown, isTrue);
      expect(r.source, SecuritySource.none);
    });

    final ios = <int, (WifiSecurityTier, String)>{
      0: (WifiSecurityTier.open, 'Open — unencrypted'),
      1: (WifiSecurityTier.wep, 'WEP — broken'),
      2: (
        WifiSecurityTier.personal,
        'WPA/WPA2/WPA3 Personal (iOS does not say which)',
      ),
      3: (
        WifiSecurityTier.enterprise,
        'WPA/WPA2/WPA3-Enterprise (802.1X; iOS does not report the version)',
      ),
    };
    ios.forEach((code, want) {
      test('iOS code $code', () {
        final r = SecurityResolver.resolve(
          negotiated: SecurityResolver.fromIosCode(code),
        );
        expect(r.tier, want.$1);
        expect(r.label, want.$2);
        expect(r.source, SecuritySource.negotiated);
      });
    });

    test('iOS code 4 is unknown', () {
      final r = SecurityResolver.resolve(
        negotiated: SecurityResolver.fromIosCode(4),
      );
      expect(r.isUnknown, isTrue);
    });

    test('an open or WEP link implies its cipher', () {
      expect(
        SecurityResolver.resolve(negotiated: NegotiatedSecurity.open).cipher,
        'None',
      );
      expect(
        SecurityResolver.resolve(negotiated: NegotiatedSecurity.wep).cipher,
        'WEP (RC4)',
      );
      expect(
        SecurityResolver.resolve(negotiated: NegotiatedSecurity.sae).cipher,
        isNull,
      );
    });
  });

  group('SecurityResolver.resolve merge rules', () {
    test('nothing at all is unknown', () {
      final r = SecurityResolver.resolve();
      expect(r.isUnknown, isTrue);
      expect(r.source, SecuritySource.none);
      expect(r.label, 'Unknown');
    });

    test('an unknown negotiated type and an unreadable scan are unknown', () {
      final r = SecurityResolver.resolve(
        negotiated: NegotiatedSecurity.unknown,
        advertised: _ad('[RSN-?-CCMP][ESS]'),
      );
      expect(r.isUnknown, isTrue);
    });

    test('no negotiated type falls back to the advertised capabilities', () {
      for (final negotiated in [null, NegotiatedSecurity.unknown]) {
        final ad = _ad(_wpa2Mixed, sdkInt: 34);
        final r =
            SecurityResolver.resolve(negotiated: negotiated, advertised: ad);
        expect(r.source, SecuritySource.advertised);
        expect(r.tier, WifiSecurityTier.wpa2);
        expect(r.label, 'WPA2-PSK, TKIP still accepted');
        expect(r.cipher, 'CCMP (AES-128)');
        expect(r.pmf, PmfState.absent);
        expect(r.capabilitiesRaw, _wpa2Mixed);
        expect(r.wps, isFalse);
        expect(r.offersTkip, isTrue);
      }
    });

    test('the negotiated type wins over the advertised one', () {
      final r = SecurityResolver.resolve(
        negotiated: NegotiatedSecurity.open,
        advertised: _ad(_wpa2),
      );
      expect(r.tier, WifiSecurityTier.open);
      expect(r.source, SecuritySource.negotiated);
      // The open link has no cipher, whatever the advertisement lists.
      expect(r.cipher, 'None');
      expect(r.capabilitiesRaw, _wpa2);
    });

    test('a negotiated link keeps the advertised cipher, PMF and WPS', () {
      final r = SecurityResolver.resolve(
        negotiated: NegotiatedSecurity.sae,
        advertised: _ad('[RSN-SAE-GCMP-256][ESS][WPS][MFPR][MFPC]'),
      );
      expect(r.tier, WifiSecurityTier.wpa3);
      expect(r.cipher, 'GCMP-256');
      expect(r.pmf, PmfState.requiredByAp);
      expect(r.wps, isTrue);
      expect(r.offersTkip, isFalse);
    });

    test('the open half of an OWE transition pair joined openly is open', () {
      final r = SecurityResolver.resolve(
        negotiated: NegotiatedSecurity.open,
        advertised: _ad(_oweOpenHalf),
      );
      expect(r.tier, WifiSecurityTier.open);
      expect(r.cipher, 'None');
    });

    test('the hidden half of an OWE transition pair is OWE either way', () {
      for (final negotiated in [null, NegotiatedSecurity.owe]) {
        final r = SecurityResolver.resolve(
          negotiated: negotiated,
          advertised: _ad(_oweHiddenHalf),
        );
        expect(r.tier, WifiSecurityTier.owe, reason: '$negotiated');
        expect(r.cipher, 'CCMP (AES-128)', reason: '$negotiated');
        expect(r.pmf, PmfState.requiredByAp, reason: '$negotiated');
      }
    });

    test('an advertised open network with no negotiated type stays open', () {
      final r = SecurityResolver.resolve(advertised: _ad(_open));
      expect(r.tier, WifiSecurityTier.open);
      expect(r.source, SecuritySource.advertised);
    });
  });

  group('SecurityResolver.resolve: PSK refined by the scan', () {
    final expected = <String, (WifiSecurityTier, String)>{
      _wpa2: (WifiSecurityTier.wpa2, 'WPA2-PSK'),
      _wpa2Mixed: (WifiSecurityTier.wpa2, 'WPA2-PSK, TKIP still accepted'),
      _wpa2TkipOnly: (
        WifiSecurityTier.wpa,
        'WPA2-PSK with TKIP only — legacy',
      ),
      _wpa1: (WifiSecurityTier.wpa, 'WPA-PSK — legacy'),
      _transition: (
        WifiSecurityTier.wpa2,
        'WPA2-PSK (this access point also offers WPA3)',
      ),
      _transitionTkip: (
        WifiSecurityTier.wpa2,
        'WPA2-PSK (this access point also offers WPA3), TKIP still accepted',
      ),
      // Scan results that do not describe a PSK link leave the version
      // unknown rather than borrow a label.
      _sae: (
        WifiSecurityTier.personal,
        'WPA/WPA2-Personal (version not reported)',
      ),
      _eap: (
        WifiSecurityTier.personal,
        'WPA/WPA2-Personal (version not reported)',
      ),
      _wpa1Eap: (
        WifiSecurityTier.personal,
        'WPA/WPA2-Personal (version not reported)',
      ),
      _open: (
        WifiSecurityTier.personal,
        'WPA/WPA2-Personal (version not reported)',
      ),
    };
    expected.forEach((caps, want) {
      test(caps, () {
        final r = SecurityResolver.resolve(
          negotiated: NegotiatedSecurity.psk,
          advertised: _ad(caps),
        );
        expect(r.tier, want.$1);
        expect(r.label, want.$2);
        expect(r.source, SecuritySource.negotiated);
        expect(r.capabilitiesRaw, caps);
      });
    });

    test('the TKIP caveat survives into the resolved fields', () {
      final r = SecurityResolver.resolve(
        negotiated: NegotiatedSecurity.psk,
        advertised: _ad(_wpa2Mixed),
      );
      expect(r.offersTkip, isTrue);
      expect(r.label, contains('TKIP still accepted'));
    });
  });

  group('SecurityResolver.resolve: SAE and the scan', () {
    final expected = <String?, (WifiSecurityTier, String)>{
      _transition: (
        WifiSecurityTier.wpa2wpa3,
        'WPA3-SAE (transition mode: WPA2 also accepted)',
      ),
      _transitionTkip: (
        WifiSecurityTier.wpa2wpa3,
        'WPA3-SAE (transition mode: WPA2 also accepted), TKIP still accepted',
      ),
      // The scan shows WPA2-PSK only, yet this device joined with SAE: the
      // access point accepts both (an RSN Override access point read by an
      // Android release that does not parse the override).
      _wpa2: (
        WifiSecurityTier.wpa2wpa3,
        'WPA3-SAE (transition mode: WPA2 also accepted)',
      ),
      _sae: (WifiSecurityTier.wpa3, 'WPA3-SAE'),
      _eap: (WifiSecurityTier.wpa3, 'WPA3-SAE'),
      null: (WifiSecurityTier.wpa3, 'WPA3-SAE'),
    };
    expected.forEach((caps, want) {
      test(caps ?? 'no scan result', () {
        final r = SecurityResolver.resolve(
          negotiated: NegotiatedSecurity.sae,
          advertised: caps == null ? null : _ad(caps),
        );
        expect(r.tier, want.$1);
        expect(r.label, want.$2);
        expect(r.source, SecuritySource.negotiated);
      });
    });
  });

  group('SecurityResolver.resolve: EAP refined by the scan', () {
    final expected = <String?, (WifiSecurityTier, String)>{
      _eap: (WifiSecurityTier.enterprise, 'WPA2-Enterprise (802.1X)'),
      _eapWpa3Transition: (
        WifiSecurityTier.enterprise,
        'WPA3-Enterprise (transition)',
      ),
      _eapTkipOnly: (
        WifiSecurityTier.wpa,
        'WPA2-Enterprise (802.1X) with TKIP only — legacy',
      ),
      _wpa1Eap: (WifiSecurityTier.wpa, 'WPA-Enterprise (802.1X) — legacy'),
      // A PSK scan result does not describe an 802.1X link.
      _wpa1: (WifiSecurityTier.enterprise, 'WPA/WPA2-Enterprise (802.1X)'),
      _wpa2: (WifiSecurityTier.enterprise, 'WPA/WPA2-Enterprise (802.1X)'),
      null: (WifiSecurityTier.enterprise, 'WPA/WPA2-Enterprise (802.1X)'),
    };
    expected.forEach((caps, want) {
      test(caps ?? 'no scan result', () {
        final r = SecurityResolver.resolve(
          negotiated: NegotiatedSecurity.eap,
          advertised: caps == null ? null : _ad(caps),
        );
        expect(r.tier, want.$1);
        expect(r.label, want.$2);
      });
    });
  });

  group('SecurityResolver.resolve: iOS', () {
    test('personal is never graded as a WPA version', () {
      for (final caps in [_sae, _wpa2, _transition, _wpa1, null]) {
        final r = SecurityResolver.resolve(
          negotiated: NegotiatedSecurity.personal,
          advertised: caps == null ? null : _ad(caps),
        );
        expect(r.tier, WifiSecurityTier.personal, reason: '$caps');
        expect(r.isUngraded, isTrue, reason: '$caps');
        expect(r.label, isNot(contains('WPA3-SAE')), reason: '$caps');
      }
    });

    test('enterprise says iOS does not report the version', () {
      final r =
          SecurityResolver.resolve(negotiated: NegotiatedSecurity.enterprise);
      expect(r.tier, WifiSecurityTier.enterprise);
      expect(r.label, contains('iOS does not report the version'));
      expect(r.isUngraded, isFalse);
    });
  });

  group('SecurityResolver.resolve: versionReported', () {
    test('802.1X with no version reported is flagged', () {
      for (final negotiated in [
        NegotiatedSecurity.eap,
        NegotiatedSecurity.enterprise,
      ]) {
        final r = SecurityResolver.resolve(negotiated: negotiated);
        expect(r.tier, WifiSecurityTier.enterprise, reason: '$negotiated');
        expect(r.versionReported, isFalse, reason: '$negotiated');
      }
    });

    test('an 802.1X scan result supplies the version', () {
      final r = SecurityResolver.resolve(
        negotiated: NegotiatedSecurity.eap,
        advertised:
            WifiCapabilityParser.parse('[WPA2-EAP-CCMP][RSN-EAP-CCMP][ESS]'),
      );
      expect(r.tier, WifiSecurityTier.enterprise);
      expect(r.versionReported, isTrue);
    });

    test('every other negotiated type reports its version', () {
      for (final negotiated in NegotiatedSecurity.values.where((n) =>
          n != NegotiatedSecurity.eap &&
          n != NegotiatedSecurity.enterprise &&
          n != NegotiatedSecurity.unknown)) {
        expect(SecurityResolver.resolve(negotiated: negotiated).versionReported,
            isTrue,
            reason: '$negotiated');
      }
    });
  });
}
