import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/domain/wifi_capability_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// One capabilities string as a real device prints it, and everything the
/// parser must read out of it.
class _Case {
  const _Case(
    this.name,
    this.capabilities, {
    this.sdkInt,
    required this.tier,
    required this.label,
    required this.cipher,
    required this.pmf,
    required this.auth,
    this.wps = false,
    this.offersTkip = false,
    this.offersLegacyWpa = false,
  });

  final String name;
  final String capabilities;
  final int? sdkInt;
  final WifiSecurityTier tier;
  final String label;
  final String cipher;
  final PmfState pmf;
  final AdvertisedAuth auth;
  final bool wps;
  final bool offersTkip;
  final bool offersLegacyWpa;
}

const _cases = <_Case>[
  // --- Android 7-9: the RSN element is printed as "WPA2", never "RSN". ---
  _Case(
    'Android 8-9 WPA2-PSK',
    '[WPA2-PSK-CCMP][ESS]',
    sdkInt: 28,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 7 WPA2-PSK with WPS before ESS',
    '[WPA2-PSK-CCMP][WPS][ESS]',
    sdkInt: 24,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    wps: true,
  ),
  _Case(
    'Android 8+ WPA2-PSK with WPS after ESS',
    '[WPA2-PSK-CCMP][ESS][WPS]',
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    wps: true,
  ),
  _Case(
    'Android 7 wpa_supplicant WPS push-button token',
    '[WPA2-PSK-CCMP][WPS-PBC][ESS]',
    sdkInt: 24,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    wps: true,
  ),
  _Case(
    'Android 7 wpa_supplicant WPS PIN token',
    '[WPA2-PSK-CCMP][WPS-PIN][ESS]',
    sdkInt: 24,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    wps: true,
  ),
  _Case(
    'Android 7-9 WPA/WPA2 mixed mode with TKIP',
    '[WPA-PSK-CCMP+TKIP][WPA2-PSK-CCMP+TKIP][ESS]',
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK, TKIP still accepted',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    offersTkip: true,
    offersLegacyWpa: true,
  ),
  _Case(
    'Android 7 gscan result without a cipher list',
    '[WPA2-PSK][ESS]',
    sdkInt: 24,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'Unknown',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 7 wpa_supplicant pre-authentication suffix',
    '[WPA2-PSK-CCMP-preauth][ESS]',
    sdkInt: 24,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 9 fast-transition PSK',
    '[WPA2-FT/PSK-CCMP][ESS]',
    sdkInt: 28,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 8-9 old EAP name',
    '[WPA2-EAP-CCMP][ESS]',
    sdkInt: 28,
    tier: WifiSecurityTier.enterprise,
    label: 'WPA2-Enterprise (802.1X)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.enterprise,
  ),

  // --- Android 10-13: an RSN group plus a WPA2 duplicate for PSK/EAP. ---
  _Case(
    'Android 10+ WPA2-PSK',
    '[WPA2-PSK-CCMP][RSN-PSK-CCMP][ESS]',
    sdkInt: 30,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 12+ WPA2/WPA3 transition',
    '[WPA2-PSK-CCMP][RSN-PSK+SAE-CCMP][ESS][MFPC]',
    sdkInt: 33,
    tier: WifiSecurityTier.wpa2wpa3,
    label: 'WPA2/WPA3 transition',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.capable,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 10-11 transition without PMF flags: at least capable',
    '[WPA2-PSK-CCMP][RSN-PSK+SAE-CCMP][ESS]',
    sdkInt: 30,
    tier: WifiSecurityTier.wpa2wpa3,
    label: 'WPA2/WPA3 transition',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.capable,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 12+ WPA3-SAE only',
    '[RSN-SAE-CCMP][ESS][MFPR][MFPC]',
    sdkInt: 33,
    tier: WifiSecurityTier.wpa3,
    label: 'WPA3-SAE',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 10-11 SAE only without flags: PMF required by the standard',
    '[RSN-SAE-CCMP][ESS]',
    sdkInt: 30,
    tier: WifiSecurityTier.wpa3,
    label: 'WPA3-SAE',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 12+ OWE',
    '[RSN-OWE-CCMP][ESS][MFPR][MFPC]',
    sdkInt: 33,
    tier: WifiSecurityTier.owe,
    label: 'Enhanced Open (OWE)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.other,
  ),
  _Case(
    'Fast-transition SAE beside SAE',
    '[RSN-FT/SAE+SAE-CCMP][ESS][MFPR][MFPC]',
    tier: WifiSecurityTier.wpa3,
    label: 'WPA3-SAE',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 14 Wi-Fi 7 SAE extended key',
    '[RSN-SAE_EXT_KEY-GCMP-256][ESS][MFPR][MFPC]',
    sdkInt: 34,
    tier: WifiSecurityTier.wpa3,
    label: 'WPA3-SAE',
    cipher: 'GCMP-256',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'PSK-SHA256 counts as PSK',
    '[RSN-PSK-SHA256-CCMP][ESS][MFPR][MFPC]',
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.personal,
  ),

  // --- Android 16: CCMP renamed CCMP-128; PMF flags always printed. ---
  _Case(
    'Android 16 WPA2-PSK, no PMF flags means absent',
    '[WPA2-PSK-CCMP-128][RSN-PSK-CCMP-128][ESS]',
    sdkInt: 36,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.absent,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 16 SAE with CCMP-256',
    '[RSN-SAE-CCMP-256][ESS][MFPR][MFPC]',
    sdkInt: 36,
    tier: WifiSecurityTier.wpa3,
    label: 'WPA3-SAE',
    cipher: 'CCMP-256',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 16 SAE with GCMP-128',
    '[RSN-SAE-GCMP-128][ESS][MFPR][MFPC]',
    sdkInt: 36,
    tier: WifiSecurityTier.wpa3,
    label: 'WPA3-SAE',
    cipher: 'GCMP-128',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 16 FT/PSK-SHA384',
    '[RSN-FT/PSK-SHA384-GCMP-256][ESS][MFPC]',
    sdkInt: 36,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'GCMP-256',
    pmf: PmfState.capable,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 16 PASN beside PSK is ignored',
    '[WPA2-PSK-CCMP-128][RSN-PSK+PASN-CCMP-128][ESS][MFPC]',
    sdkInt: 36,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.capable,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Android 16 EAP-FT-SHA384 counts as EAP',
    '[WPA2-EAP/SHA1-CCMP-128][RSN-EAP/SHA1+EAP-FT-SHA384-CCMP-128][ESS]',
    sdkInt: 36,
    tier: WifiSecurityTier.enterprise,
    label: 'WPA2-Enterprise (802.1X)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.absent,
    auth: AdvertisedAuth.enterprise,
  ),
  _Case(
    'Android 15 RSN Override adds a second RSN group',
    '[WPA2-PSK-CCMP][RSN-PSK-CCMP][RSN-SAE-GCMP-256][ESS][MFPC][RSNO]',
    sdkInt: 35,
    tier: WifiSecurityTier.wpa2wpa3,
    label: 'WPA2/WPA3 transition',
    cipher: 'GCMP-256',
    pmf: PmfState.capable,
    auth: AdvertisedAuth.personal,
  ),

  // --- TKIP. ---
  _Case(
    'Android 10+ TKIP-only WPA2 is legacy',
    '[WPA2-PSK-TKIP][RSN-PSK-TKIP][ESS]',
    tier: WifiSecurityTier.wpa,
    label: 'WPA2-PSK with TKIP only — legacy',
    cipher: 'TKIP (deprecated)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    offersTkip: true,
  ),
  _Case(
    'Android 7-9 TKIP-only WPA2 is legacy',
    '[WPA2-PSK-TKIP][ESS]',
    sdkInt: 28,
    tier: WifiSecurityTier.wpa,
    label: 'WPA2-PSK with TKIP only — legacy',
    cipher: 'TKIP (deprecated)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    offersTkip: true,
  ),
  _Case(
    'WPA1 only',
    '[WPA-PSK-TKIP][ESS]',
    tier: WifiSecurityTier.wpa,
    label: 'WPA-PSK — legacy',
    cipher: 'TKIP (deprecated)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    offersTkip: true,
    offersLegacyWpa: true,
  ),
  _Case(
    'Android 11+ WPA/WPA2 mixed mode with TKIP',
    '[WPA-PSK-CCMP+TKIP][WPA2-PSK-CCMP+TKIP][RSN-PSK-CCMP+TKIP][ESS]',
    sdkInt: 30,
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK, TKIP still accepted',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    offersTkip: true,
    offersLegacyWpa: true,
  ),
  _Case(
    'A TKIP-only WPA1 group beside a CCMP WPA2 group',
    '[WPA-PSK-TKIP][WPA2-PSK-CCMP][RSN-PSK-CCMP][ESS]',
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK, TKIP still accepted',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    offersTkip: true,
    offersLegacyWpa: true,
  ),
  _Case(
    'A CCMP-only WPA1 group: WPA accepted, TKIP never named',
    '[WPA-PSK-CCMP][WPA2-PSK-CCMP][RSN-PSK-CCMP][ESS]',
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK, WPA also accepted',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
    offersLegacyWpa: true,
  ),
  _Case(
    'Transition mode that still accepts TKIP',
    '[WPA2-PSK-CCMP+TKIP][RSN-PSK+SAE-CCMP+TKIP][ESS][MFPC]',
    tier: WifiSecurityTier.wpa2wpa3,
    label: 'WPA2/WPA3 transition, TKIP still accepted',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.capable,
    auth: AdvertisedAuth.personal,
    offersTkip: true,
  ),
  _Case(
    'TKIP-only WPA2-Enterprise is legacy',
    '[WPA2-EAP/SHA1-TKIP][RSN-EAP/SHA1-TKIP][ESS]',
    tier: WifiSecurityTier.wpa,
    label: 'WPA2-Enterprise (802.1X) with TKIP only — legacy',
    cipher: 'TKIP (deprecated)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.enterprise,
    offersTkip: true,
  ),
  _Case(
    'WPA1 Enterprise is legacy, never labelled WPA2',
    '[WPA-EAP-TKIP][ESS]',
    tier: WifiSecurityTier.wpa,
    label: 'WPA-Enterprise (802.1X) — legacy',
    cipher: 'TKIP (deprecated)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.enterprise,
    offersTkip: true,
    offersLegacyWpa: true,
  ),

  // --- OWE transition pair. ---
  _Case(
    'Hidden OWE half of a transition pair is OWE, not open',
    '[RSN-OWE-CCMP][RSN-OWE_TRANSITION-CCMP][ESS][MFPR][MFPC]',
    sdkInt: 33,
    tier: WifiSecurityTier.owe,
    label: 'Enhanced Open (OWE)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.other,
  ),
  _Case(
    'Hidden OWE half without PMF flags: required by the standard',
    '[RSN-OWE-CCMP][RSN-OWE_TRANSITION-CCMP][ESS]',
    sdkInt: 31,
    tier: WifiSecurityTier.owe,
    label: 'Enhanced Open (OWE)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.other,
  ),
  _Case(
    'Open half of a transition pair encrypts nothing',
    '[RSN-OWE_TRANSITION-CCMP][ESS]',
    sdkInt: 33,
    tier: WifiSecurityTier.oweTransition,
    label: 'Open (OWE transition)',
    cipher: 'None',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
  ),
  _Case(
    'Open half on Android 14+: PMF absent',
    '[RSN-OWE_TRANSITION-CCMP][ESS]',
    sdkInt: 34,
    tier: WifiSecurityTier.oweTransition,
    label: 'Open (OWE transition)',
    cipher: 'None',
    pmf: PmfState.absent,
    auth: AdvertisedAuth.none,
  ),

  // --- OSEN and DPP: graded alone, ignored beside PSK/SAE/EAP. ---
  _Case(
    'OSEN (Passpoint sign-up) is not open',
    '[OSEN-OSEN-CCMP][ESS]',
    tier: WifiSecurityTier.owe,
    label: 'OSEN (Passpoint sign-up)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.other,
  ),
  _Case(
    'OSEN beside WPA2-PSK is graded by the PSK',
    '[WPA2-PSK-CCMP][RSN-PSK-CCMP][OSEN-OSEN-CCMP][ESS]',
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'DPP only is Wi-Fi Easy Connect',
    '[RSN-DPP-CCMP][ESS][MFPR][MFPC]',
    sdkInt: 33,
    tier: WifiSecurityTier.wpa3,
    label: 'Wi-Fi Easy Connect (DPP)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.other,
  ),
  _Case(
    'DPP beside SAE is graded by the SAE',
    '[RSN-SAE+DPP-CCMP][ESS][MFPR][MFPC]',
    tier: WifiSecurityTier.wpa3,
    label: 'WPA3-SAE',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'DPP beside PSK is graded by the PSK',
    '[WPA2-PSK-CCMP][RSN-PSK+DPP-CCMP][ESS][MFPC]',
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.capable,
    auth: AdvertisedAuth.personal,
  ),

  // --- Open, WPS, WEP. ---
  _Case(
    'Open network',
    '[ESS]',
    tier: WifiSecurityTier.open,
    label: 'Open — unencrypted',
    cipher: 'None',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
  ),
  _Case(
    'Open network on Android 14+: PMF absent',
    '[ESS]',
    sdkInt: 34,
    tier: WifiSecurityTier.open,
    label: 'Open — unencrypted',
    cipher: 'None',
    pmf: PmfState.absent,
    auth: AdvertisedAuth.none,
  ),
  _Case(
    'Open network advertising WPS',
    '[ESS][WPS]',
    tier: WifiSecurityTier.open,
    label: 'Open — unencrypted',
    cipher: 'None',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
    wps: true,
  ),
  _Case(
    'Ad-hoc open network',
    '[IBSS]',
    tier: WifiSecurityTier.open,
    label: 'Open — unencrypted',
    cipher: 'None',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
  ),
  _Case(
    'WEP',
    '[WEP][ESS]',
    tier: WifiSecurityTier.wep,
    label: 'WEP — broken',
    cipher: 'WEP (RC4)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
  ),

  // --- Enterprise and Suite-B. ---
  _Case(
    'Android 12+ WPA2-Enterprise',
    '[WPA2-EAP/SHA1-CCMP][RSN-EAP/SHA1-CCMP][ESS]',
    sdkInt: 33,
    tier: WifiSecurityTier.enterprise,
    label: 'WPA2-Enterprise (802.1X)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.enterprise,
  ),
  _Case(
    'Android 12+ WPA3-Enterprise only',
    '[RSN-EAP/SHA256-CCMP][ESS][MFPR][MFPC]',
    sdkInt: 33,
    tier: WifiSecurityTier.enterprise,
    label: 'WPA3-Enterprise',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.enterprise,
  ),
  _Case(
    'Android 12+ WPA3-Enterprise transition',
    '[WPA2-EAP/SHA1+EAP/SHA256-CCMP][RSN-EAP/SHA1+EAP/SHA256-CCMP][ESS][MFPC]',
    sdkInt: 33,
    tier: WifiSecurityTier.enterprise,
    label: 'WPA3-Enterprise (transition)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.capable,
    auth: AdvertisedAuth.enterprise,
  ),
  _Case(
    'SHA-256 suite without readable PMF flags: either version',
    '[RSN-EAP/SHA256-CCMP][ESS]',
    sdkInt: 31,
    tier: WifiSecurityTier.enterprise,
    label: 'WPA2/WPA3-Enterprise (802.1X)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.enterprise,
  ),
  _Case(
    'SHA-256 suite on Android 14+ with no PMF flags is WPA2',
    '[RSN-EAP/SHA256-CCMP][ESS]',
    sdkInt: 34,
    tier: WifiSecurityTier.enterprise,
    label: 'WPA2-Enterprise (802.1X)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.absent,
    auth: AdvertisedAuth.enterprise,
  ),
  _Case(
    'Fast-transition EAP',
    '[WPA2-FT/EAP-CCMP][RSN-FT/EAP-CCMP][ESS]',
    tier: WifiSecurityTier.enterprise,
    label: 'WPA2-Enterprise (802.1X)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.enterprise,
  ),
  _Case(
    'FILS beside EAP',
    '[RSN-EAP/SHA1+EAP-FILS-SHA256-CCMP][ESS][MFPC]',
    sdkInt: 33,
    tier: WifiSecurityTier.enterprise,
    label: 'WPA2-Enterprise (802.1X)',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.capable,
    auth: AdvertisedAuth.enterprise,
  ),
  _Case(
    'WPA3-Enterprise 192-bit',
    '[RSN-EAP_SUITE_B_192-GCMP-256][ESS][MFPR][MFPC]',
    sdkInt: 33,
    tier: WifiSecurityTier.enterprise192,
    label: 'WPA3-Enterprise 192-bit',
    cipher: 'GCMP-256',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.enterprise,
  ),
  _Case(
    'Android 10-11 Suite-B without flags: PMF required by the standard',
    '[RSN-EAP_SUITE_B_192-GCMP-256][ESS]',
    sdkInt: 30,
    tier: WifiSecurityTier.enterprise192,
    label: 'WPA3-Enterprise 192-bit',
    cipher: 'GCMP-256',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.enterprise,
  ),
  _Case(
    'Android 7 wpa_supplicant Suite-B name',
    '[WPA2-EAP-SUITE-B-192-GCMP-256][ESS]',
    sdkInt: 24,
    tier: WifiSecurityTier.enterprise192,
    label: 'WPA3-Enterprise 192-bit',
    cipher: 'GCMP-256',
    pmf: PmfState.requiredByAp,
    auth: AdvertisedAuth.enterprise,
  ),

  // --- WAPI. ---
  _Case(
    'WAPI-PSK',
    '[WAPI-WAPI-PSK-SMS4][ESS]',
    tier: WifiSecurityTier.wapi,
    label: 'WAPI-PSK',
    cipher: 'SMS4',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.other,
  ),
  _Case(
    'WAPI-CERT',
    '[WAPI-WAPI-CERT-SMS4][ESS]',
    tier: WifiSecurityTier.wapi,
    label: 'WAPI-CERT',
    cipher: 'SMS4',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.other,
  ),

  // --- Unknown: a security group with no suite this parser knows. ---
  _Case(
    'Unknown AKM',
    '[RSN-?-CCMP][ESS]',
    tier: WifiSecurityTier.unknown,
    label: 'Unknown (unrecognised AKM)',
    cipher: 'Unknown',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
  ),
  _Case(
    'Android 7 wpa_supplicant could not parse the RSN element',
    '[WPA2-?][ESS]',
    sdkInt: 24,
    tier: WifiSecurityTier.unknown,
    label: 'Unknown (unrecognised AKM)',
    cipher: 'Unknown',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
  ),
  _Case(
    'Truncated RSN element with no suite list is unknown, not open',
    '[RSN-CCMP][ESS]',
    tier: WifiSecurityTier.unknown,
    label: 'Unknown (unrecognised AKM)',
    cipher: 'Unknown',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
  ),
  _Case(
    'Bare RSN group is unknown, not open',
    '[RSN][ESS]',
    tier: WifiSecurityTier.unknown,
    label: 'Unknown (unrecognised AKM)',
    cipher: 'Unknown',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
  ),
  _Case(
    'PASN alone is not an association suite',
    '[RSN-PASN-CCMP-128][ESS]',
    tier: WifiSecurityTier.unknown,
    label: 'Unknown (unrecognised AKM)',
    cipher: 'Unknown',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
  ),
  _Case(
    'A known suite beside an unknown one is graded by the known one',
    '[RSN-PSK+?-CCMP][ESS]',
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'CCMP (AES-128)',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'An unknown cipher is reported unknown, not guessed',
    '[RSN-PSK-?][ESS]',
    tier: WifiSecurityTier.wpa2,
    label: 'WPA2-PSK',
    cipher: 'Unknown',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.personal,
  ),
  _Case(
    'Text with no bracketed token is unreadable, not open',
    'garbage',
    tier: WifiSecurityTier.unknown,
    label: 'Unknown (unreadable capabilities)',
    cipher: 'Unknown',
    pmf: PmfState.unknown,
    auth: AdvertisedAuth.none,
  ),
];

void main() {
  group('WifiCapabilityParser.parse', () {
    for (final c in _cases) {
      test('${c.name}: ${c.capabilities}', () {
        final p = WifiCapabilityParser.parse(c.capabilities, sdkInt: c.sdkInt);
        expect(p.tier, c.tier, reason: 'tier');
        expect(p.label, c.label, reason: 'label');
        expect(p.cipher, c.cipher, reason: 'cipher');
        expect(p.pmf, c.pmf, reason: 'pmf');
        expect(p.auth, c.auth, reason: 'auth');
        expect(p.wps, c.wps, reason: 'wps');
        expect(p.offersTkip, c.offersTkip, reason: 'offersTkip');
        expect(p.offersLegacyWpa, c.offersLegacyWpa, reason: 'offersLegacyWpa');
        expect(p.raw, c.capabilities.trim(), reason: 'raw');
      });
    }

    test('never names TKIP in a label unless a TKIP token is present', () {
      for (final c in _cases.where((c) => !c.capabilities.contains('TKIP'))) {
        final p = WifiCapabilityParser.parse(c.capabilities, sdkInt: c.sdkInt);
        expect(p.label, isNot(contains('TKIP')), reason: c.capabilities);
        expect(p.cipher, isNot(contains('TKIP')), reason: c.capabilities);
        expect(p.offersTkip, isFalse, reason: c.capabilities);
      }
    });

    test('an empty or blank string is the unknown sentinel', () {
      for (final s in ['', '   ']) {
        final p = WifiCapabilityParser.parse(s);
        expect(p.tier, WifiSecurityTier.unknown);
        expect(p.label, 'Unknown');
        expect(p.cipher, 'Unknown');
        expect(p.pmf, PmfState.unknown);
        expect(p.raw, '');
        expect(p.isSecured, isNull);
      }
    });

    test('group and flag order does not change the result', () {
      const pairs = [
        (
          '[WPA2-PSK-CCMP][RSN-PSK+SAE-CCMP][ESS][MFPC]',
          '[MFPC][ESS][RSN-PSK+SAE-CCMP][WPA2-PSK-CCMP]',
        ),
        (
          '[RSN-OWE-CCMP][RSN-OWE_TRANSITION-CCMP][ESS][MFPR][MFPC]',
          '[ESS][RSN-OWE_TRANSITION-CCMP][MFPC][RSN-OWE-CCMP][MFPR]',
        ),
        (
          '[WPA-PSK-CCMP+TKIP][WPA2-PSK-CCMP+TKIP][ESS][WPS]',
          '[WPS][WPA2-PSK-CCMP+TKIP][ESS][WPA-PSK-CCMP+TKIP]',
        ),
      ];
      for (final (a, b) in pairs) {
        final pa = WifiCapabilityParser.parse(a);
        final pb = WifiCapabilityParser.parse(b);
        expect(pb.tier, pa.tier, reason: b);
        expect(pb.label, pa.label, reason: b);
        expect(pb.cipher, pa.cipher, reason: b);
        expect(pb.pmf, pa.pmf, reason: b);
        expect(pb.wps, pa.wps, reason: b);
      }
    });

    test('a missing PMF flag is absent only on Android 14 and later', () {
      const caps = '[WPA2-PSK-CCMP][RSN-PSK-CCMP][ESS]';
      final expected = <int?, PmfState>{
        null: PmfState.unknown,
        24: PmfState.unknown,
        30: PmfState.unknown,
        33: PmfState.unknown,
        34: PmfState.absent,
        36: PmfState.absent,
      };
      expected.forEach((sdk, pmf) {
        expect(WifiCapabilityParser.parse(caps, sdkInt: sdk).pmf, pmf,
            reason: 'sdkInt $sdk');
      });
    });

    test('PMF flags win over the SDK level and the suite', () {
      expect(
        WifiCapabilityParser.parse('[RSN-PSK-CCMP][ESS][MFPC]', sdkInt: 24).pmf,
        PmfState.capable,
      );
      expect(
        WifiCapabilityParser.parse('[RSN-PSK-CCMP][ESS][MFPR][MFPC]').pmf,
        PmfState.requiredByAp,
      );
      // An SAE-only access point that prints only MFPC is reported as it
      // advertises itself, not as the standard says it should.
      expect(
        WifiCapabilityParser.parse('[RSN-SAE-CCMP][ESS][MFPC]').pmf,
        PmfState.capable,
      );
    });

    test('isSecured follows the tier', () {
      final expected = <String, bool?>{
        '[ESS]': false,
        '[RSN-OWE_TRANSITION-CCMP][ESS]': false,
        '[RSN-OWE-CCMP][RSN-OWE_TRANSITION-CCMP][ESS]': true,
        '[WEP][ESS]': true,
        '[WPA-PSK-TKIP][ESS]': true,
        '[WPA2-PSK-CCMP][ESS]': true,
        '[RSN-?-CCMP][ESS]': null,
      };
      expected.forEach((caps, secured) {
        expect(WifiCapabilityParser.parse(caps).isSecured, secured,
            reason: caps);
      });
    });

    test('oweTransitionMode marks both halves of a pair and nothing else', () {
      final expected = <String, (WifiSecurityTier, bool)>{
        '[RSN-OWE-CCMP][RSN-OWE_TRANSITION-CCMP][ESS][MFPR][MFPC]': (
          WifiSecurityTier.owe,
          true,
        ),
        '[RSN-OWE_TRANSITION-CCMP][ESS]': (
          WifiSecurityTier.oweTransition,
          true,
        ),
        '[RSN-OWE-CCMP][ESS][MFPR][MFPC]': (WifiSecurityTier.owe, false),
        '[WPA2-PSK-CCMP][RSN-PSK-CCMP][ESS]': (WifiSecurityTier.wpa2, false),
        '[ESS]': (WifiSecurityTier.open, false),
      };
      expected.forEach((caps, want) {
        final p = WifiCapabilityParser.parse(caps);
        expect(p.tier, want.$1, reason: caps);
        expect(p.oweTransitionMode, want.$2, reason: caps);
      });
    });
  });

  group('CapabilityParse.annotate', () {
    test('adds the TKIP caveat, else the legacy WPA one, else nothing', () {
      final expected = <String, String>{
        '[WPA-PSK-CCMP+TKIP][WPA2-PSK-CCMP+TKIP][ESS]':
            'Base, TKIP still accepted',
        '[WPA-PSK-CCMP][WPA2-PSK-CCMP][ESS]': 'Base, WPA also accepted',
        '[WPA2-PSK-CCMP][RSN-PSK+SAE-CCMP][ESS][MFPC]': 'Base',
      };
      expected.forEach((caps, label) {
        expect(WifiCapabilityParser.parse(caps).annotate('Base'), label,
            reason: caps);
      });
    });
  });

  group('WifiCapabilityParser radio helpers', () {
    test('channelOf and bandOf', () {
      final expected = <int, (int?, String?)>{
        2412: (1, '2.4 GHz'),
        2437: (6, '2.4 GHz'),
        2484: (14, '2.4 GHz'),
        5180: (36, '5 GHz'),
        5825: (165, '5 GHz'),
        5935: (2, '6 GHz'),
        5955: (1, '6 GHz'),
        6115: (33, '6 GHz'),
        0: (null, null),
        3000: (null, null),
      };
      expected.forEach((mhz, want) {
        expect(WifiCapabilityParser.channelOf(mhz), want.$1, reason: '$mhz');
        expect(WifiCapabilityParser.bandOf(mhz), want.$2, reason: '$mhz');
      });
    });

    test('signalQualityOf', () {
      final expected = <int, String>{
        -25: 'Excellent',
        -30: 'Excellent',
        -50: 'Very good',
        -67: 'Very good',
        -70: 'Okay',
        -75: 'Weak',
        -80: 'Weak',
        -90: 'Unusable',
      };
      expected.forEach((dbm, quality) {
        expect(WifiCapabilityParser.signalQualityOf(dbm), quality,
            reason: '$dbm dBm');
      });
    });
  });
}
