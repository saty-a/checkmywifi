import 'entities/wifi_info.dart';
import 'wifi_capability_parser.dart';

/// What the operating system reports the current connection negotiated.
///
/// Android reports it through `WifiInfo.getCurrentSecurityType()` (API 31+),
/// iOS through `NEHotspotNetwork.securityType` (iOS 15+). It describes this
/// device's own association, which a scan result cannot: a WPA2/WPA3
/// transition access point advertises both, but the device joined with one.
enum NegotiatedSecurity {
  open,
  wep,

  /// Android SECURITY_TYPE_PSK: WPA-Personal or WPA2-Personal, not told apart.
  psk,

  /// WPA3-Personal.
  sae,

  /// Android SECURITY_TYPE_EAP: WPA- or WPA2-Enterprise, not told apart.
  eap,
  eapWpa3,
  eapSuiteB192,
  owe,
  wapiPsk,
  wapiCert,

  /// Android declares SECURITY_TYPE_OSEN but current releases never return
  /// it: an OSEN connection reports unknown. Mapped for completeness.
  osen,
  passpoint,
  dpp,

  /// iOS "personal": WPA, WPA2 or WPA3 Personal, not told apart.
  personal,

  /// iOS "enterprise": WPA, WPA2 or WPA3 Enterprise (802.1X), not told apart.
  enterprise,

  /// The platform answered, but with a value it calls unknown.
  unknown,
}

/// The single answer the encryption check grades: one tier, one label, and
/// where it came from.
class ResolvedSecurity {
  const ResolvedSecurity({
    required this.tier,
    required this.label,
    required this.source,
    this.cipher,
    this.pmf = PmfState.unknown,
    this.capabilitiesRaw,
    this.wps,
    this.offersTkip,
    this.versionReported = true,
  });

  static const unknown = ResolvedSecurity(
    tier: WifiSecurityTier.unknown,
    label: 'Unknown',
    source: SecuritySource.none,
  );

  final WifiSecurityTier tier;
  final String label;
  final SecuritySource source;

  /// Only ever read from the access point's advertised capabilities, or
  /// implied with certainty (an open link has no cipher). Null otherwise.
  final String? cipher;
  final PmfState pmf;
  final String? capabilitiesRaw;

  /// Null when no scan result was matched, so WPS could not be looked for.
  final bool? wps;

  /// True when the matched access point still offers the TKIP cipher, alone
  /// or beside a stronger one; null when no scan result was matched. The
  /// label already says so. This field lets a caller grade it without
  /// reading the label.
  final bool? offersTkip;

  /// False for an 802.1X link whose WPA version the system did not report:
  /// Android's EAP type with no matching 802.1X scan result, and iOS's
  /// "enterprise". Grading such a link would assume WPA2 or newer, so the
  /// encryption check marks it ungraded, exactly as it does the personal tier.
  final bool versionReported;

  bool get isUnknown => tier == WifiSecurityTier.unknown;

  /// True for a tier that says "encrypted" without saying how well.
  bool get isUngraded => tier == WifiSecurityTier.personal;
}

/// Turns the platform's raw codes and the scan's capabilities into one
/// [ResolvedSecurity]. Pure, so every mapping is unit-tested.
abstract final class SecurityResolver {
  /// Maps Android `WifiInfo.SECURITY_TYPE_*` (API 31+). Null when the
  /// platform did not report one at all (API 30 and below, or no Wi-Fi).
  ///
  /// Values, from android.net.wifi.WifiInfo:
  /// UNKNOWN -1, OPEN 0, WEP 1, PSK 2, EAP 3, SAE 4,
  /// EAP_WPA3_ENTERPRISE_192_BIT 5, OWE 6, WAPI_PSK 7, WAPI_CERT 8,
  /// EAP_WPA3_ENTERPRISE 9, OSEN 10, PASSPOINT_R1_R2 11, PASSPOINT_R3 12,
  /// DPP 13. Anything else is a value newer than this table: unknown, never
  /// guessed.
  static NegotiatedSecurity? fromAndroidCode(int? code) => switch (code) {
        null => null,
        -1 => NegotiatedSecurity.unknown,
        0 => NegotiatedSecurity.open,
        1 => NegotiatedSecurity.wep,
        2 => NegotiatedSecurity.psk,
        3 => NegotiatedSecurity.eap,
        4 => NegotiatedSecurity.sae,
        5 => NegotiatedSecurity.eapSuiteB192,
        6 => NegotiatedSecurity.owe,
        7 => NegotiatedSecurity.wapiPsk,
        8 => NegotiatedSecurity.wapiCert,
        9 => NegotiatedSecurity.eapWpa3,
        10 => NegotiatedSecurity.osen,
        11 || 12 => NegotiatedSecurity.passpoint,
        13 => NegotiatedSecurity.dpp,
        _ => NegotiatedSecurity.unknown,
      };

  /// Maps iOS `NEHotspotNetworkSecurityType` raw values (iOS 15+):
  /// open 0, WEP 1, personal 2, enterprise 3, unknown 4. Anything else is a
  /// value newer than this table: unknown, never guessed.
  static NegotiatedSecurity? fromIosCode(int? code) => switch (code) {
        null => null,
        0 => NegotiatedSecurity.open,
        1 => NegotiatedSecurity.wep,
        2 => NegotiatedSecurity.personal,
        3 => NegotiatedSecurity.enterprise,
        4 => NegotiatedSecurity.unknown,
        _ => NegotiatedSecurity.unknown,
      };

  /// Combines what the connection negotiated with what the access point
  /// advertises.
  ///
  /// The negotiated type decides the tier whenever it is known: it is this
  /// device's own link. The advertised capabilities refine it where the
  /// platform is vague — Android's PSK and EAP say neither WPA or WPA2 nor
  /// which cipher, and only the scan says whether a WPA3 network also accepts
  /// WPA2 — and supply the cipher, PMF and WPS fields, which no connection API
  /// reports. When the platform reports nothing, the advertised capabilities
  /// are all there is. iOS "personal" is never refined into a WPA version:
  /// iOS has no scan to refine it with, and its type covers all three.
  static ResolvedSecurity resolve({
    NegotiatedSecurity? negotiated,
    CapabilityParse? advertised,
  }) {
    final ad = (advertised == null ||
            advertised.tier == WifiSecurityTier.unknown)
        ? null
        : advertised;

    if (negotiated == null || negotiated == NegotiatedSecurity.unknown) {
      if (ad == null) return ResolvedSecurity.unknown;
      return ResolvedSecurity(
        tier: ad.tier,
        label: ad.label,
        source: SecuritySource.advertised,
        cipher: ad.cipher,
        pmf: ad.pmf,
        capabilitiesRaw: ad.raw,
        wps: ad.wps,
        offersTkip: ad.offersTkip,
      );
    }

    ResolvedSecurity negotiatedAs(
      WifiSecurityTier tier,
      String label, {
      String? impliedCipher,
      bool versionReported = true,
    }) =>
        ResolvedSecurity(
          tier: tier,
          label: label,
          source: SecuritySource.negotiated,
          // A cipher the link type itself fixes (an open link has none) is
          // certain, so it wins over what the access point advertises.
          cipher: impliedCipher ?? ad?.cipher,
          pmf: ad?.pmf ?? PmfState.unknown,
          capabilitiesRaw: ad?.raw,
          wps: ad?.wps,
          offersTkip: ad?.offersTkip,
          versionReported: versionReported,
        );

    // Only a scan result that asks for the same kind of credential as the
    // negotiated type may refine it. A PSK link must not borrow the label of
    // an 802.1X suite that the same access point also offers.
    final personalAd = ad?.auth == AdvertisedAuth.personal ? ad : null;
    final enterpriseAd = ad?.auth == AdvertisedAuth.enterprise ? ad : null;

    switch (negotiated) {
      case NegotiatedSecurity.open:
        return negotiatedAs(WifiSecurityTier.open, 'Open — unencrypted',
            impliedCipher: 'None');
      case NegotiatedSecurity.wep:
        return negotiatedAs(WifiSecurityTier.wep, 'WEP — broken',
            impliedCipher: 'WEP (RC4)');
      case NegotiatedSecurity.psk:
        // PSK covers WPA and WPA2, and says nothing about the cipher. Only
        // the access point's own capabilities can say which; without them the
        // version is honestly unknown. Their label is kept whole, so a "TKIP
        // only" or "TKIP still accepted" caveat survives the refinement.
        return switch (personalAd?.tier) {
          WifiSecurityTier.wpa || WifiSecurityTier.wpa2 =>
            negotiatedAs(personalAd!.tier, personalAd.label),
          WifiSecurityTier.wpa2wpa3 => negotiatedAs(
              WifiSecurityTier.wpa2,
              personalAd!
                  .annotate('WPA2-PSK (this access point also offers WPA3)'),
            ),
          _ => negotiatedAs(
              WifiSecurityTier.personal,
              'WPA/WPA2-Personal (version not reported)',
            ),
        };
      case NegotiatedSecurity.sae:
        // A transition access point still accepts WPA2, so an attacker who
        // knows the password can push other clients down to it. An access
        // point whose scan shows only WPA2-PSK while this device joined with
        // SAE accepts both as well: that is how an RSN Override access point
        // looks to an Android release that does not read the override.
        return switch (personalAd?.tier) {
          WifiSecurityTier.wpa2wpa3 || WifiSecurityTier.wpa2 => negotiatedAs(
              WifiSecurityTier.wpa2wpa3,
              personalAd!
                  .annotate('WPA3-SAE (transition mode: WPA2 also accepted)'),
            ),
          _ => negotiatedAs(
              WifiSecurityTier.wpa3,
              personalAd?.annotate('WPA3-SAE') ?? 'WPA3-SAE',
            ),
        };
      case NegotiatedSecurity.eap:
        // Like PSK, SECURITY_TYPE_EAP covers WPA- and WPA2-Enterprise and
        // says nothing about the cipher, so an 802.1X scan result refines it:
        // a legacy WPA group or a TKIP-only RSN group makes the link legacy.
        return switch (enterpriseAd?.tier) {
          WifiSecurityTier.enterprise || WifiSecurityTier.wpa =>
            negotiatedAs(enterpriseAd!.tier, enterpriseAd.label),
          _ => negotiatedAs(
              WifiSecurityTier.enterprise,
              'WPA/WPA2-Enterprise (802.1X)',
              versionReported: false,
            ),
        };
      case NegotiatedSecurity.eapWpa3:
        return negotiatedAs(WifiSecurityTier.enterprise, 'WPA3-Enterprise');
      case NegotiatedSecurity.eapSuiteB192:
        return negotiatedAs(
            WifiSecurityTier.enterprise192, 'WPA3-Enterprise 192-bit');
      case NegotiatedSecurity.owe:
        return negotiatedAs(WifiSecurityTier.owe, 'Enhanced Open (OWE)');
      case NegotiatedSecurity.wapiPsk:
        return negotiatedAs(WifiSecurityTier.wapi, 'WAPI-PSK');
      case NegotiatedSecurity.wapiCert:
        return negotiatedAs(WifiSecurityTier.wapi, 'WAPI-CERT');
      case NegotiatedSecurity.osen:
        return negotiatedAs(WifiSecurityTier.owe, 'OSEN (Passpoint sign-up)');
      case NegotiatedSecurity.passpoint:
        return negotiatedAs(
            WifiSecurityTier.enterprise, 'Passpoint (Hotspot 2.0, 802.1X)');
      case NegotiatedSecurity.dpp:
        return negotiatedAs(WifiSecurityTier.wpa3, 'Wi-Fi Easy Connect (DPP)');
      case NegotiatedSecurity.personal:
        return negotiatedAs(
          WifiSecurityTier.personal,
          'WPA/WPA2/WPA3 Personal (iOS does not say which)',
        );
      case NegotiatedSecurity.enterprise:
        // Apple's header: "WPA/WPA2/WPA3 using enterprise level security".
        return negotiatedAs(
          WifiSecurityTier.enterprise,
          'WPA/WPA2/WPA3-Enterprise (802.1X; iOS does not report the version)',
          versionReported: false,
        );
      case NegotiatedSecurity.unknown:
        return ResolvedSecurity.unknown; // handled above; kept exhaustive
    }
  }
}
