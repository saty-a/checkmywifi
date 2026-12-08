import 'entities/wifi_info.dart';

/// Which kind of credential an access point's authentication suites ask for.
///
/// The resolver checks it before letting a scan result refine what the
/// operating system negotiated: a PSK connection must not borrow the label of
/// an 802.1X suite that the same access point also advertises.
enum AdvertisedAuth {
  /// No authentication suite: an open network, the open half of an OWE
  /// transition pair, WEP, or capabilities that could not be read.
  none,

  /// A shared password: PSK, SAE, or both.
  personal,

  /// 802.1X: EAP in any of its variants, Suite-B included.
  enterprise,

  /// A family of its own: OWE, OSEN, DPP or WAPI.
  other,
}

/// The result of parsing one Android `ScanResult.capabilities` flag string.
///
/// Nothing here is guessed: every field is read out of the tokens the radio
/// driver reported, or follows from them by the standard (an SAE-only network
/// requires management-frame protection whether or not this Android release
/// prints the flag). When the string is empty or unreadable, or has a
/// security group with no authentication suite this parser recognises, the
/// tier is [WifiSecurityTier.unknown] and callers must neither credit nor
/// penalise it.
class CapabilityParse {
  const CapabilityParse({
    required this.tier,
    required this.label,
    required this.cipher,
    required this.pmf,
    required this.raw,
    this.wps = false,
    this.auth = AdvertisedAuth.none,
    this.offersTkip = false,
    this.offersLegacyWpa = false,
    this.oweTransitionMode = false,
  });

  /// Graded security tier, for scoring.
  final WifiSecurityTier tier;

  /// Human-readable security type, e.g. "WPA2-PSK" or "Open — unencrypted".
  /// It mentions TKIP or a legacy WPA group only when the string carries one.
  final String label;

  /// The strongest pairwise cipher token actually present, e.g.
  /// "CCMP (AES-128)" — the one a current device would pick. Never invented:
  /// consumer WPA2/WPA3-Personal is CCMP-128, not "AES-256", and a group that
  /// lists no cipher at all gives "Unknown", not "None".
  final String cipher;

  /// Management-frame protection, read from [MFPR]/[MFPC]. Without those
  /// flags it is what the standard requires of the suite (SAE-only, OWE and
  /// 192-bit networks require PMF; WPA2/WPA3 transition at least offers it),
  /// and otherwise unknown unless this Android release always prints them.
  /// An absent PMF is what makes deauth-driven evil-twin attacks work, so it
  /// is worth reporting on its own — but it is not the security type.
  final PmfState pmf;

  /// The untouched capabilities string, so a detail line can quote it.
  final String raw;

  /// True when the access point advertises Wi-Fi Protected Setup: `[WPS]`,
  /// or on Android 7 also `[WPS-PBC]`, `[WPS-AUTH]` or `[WPS-PIN]`.
  /// "Advertised" is all it means. Android does not read the WPS element
  /// itself, so whether PIN mode is enabled, or locked, is not known.
  final bool wps;

  /// Which kind of credential the graded suite asks for.
  final AdvertisedAuth auth;

  /// True when a WPA or RSN group still offers the TKIP cipher, alone or
  /// beside a stronger one. The label already says so; this lets a caller
  /// act on it without reading the label.
  final bool offersTkip;

  /// True when a legacy WPA (WPA1) group with a known suite is advertised,
  /// on its own or beside the RSN one.
  final bool offersLegacyWpa;

  /// True when the BSS carries the OWE Transition Mode element, which Android
  /// prints as an OWE_TRANSITION group. Both halves of an OWE transition pair
  /// carry it: the open half that broadcasts the name
  /// ([WifiSecurityTier.oweTransition]) and the hidden encrypted half that an
  /// OWE-capable device actually joins ([WifiSecurityTier.owe]). The two are
  /// one access point's two faces, not two networks.
  final bool oweTransitionMode;

  /// True when the link is encrypted, false when it is open, null when the
  /// security type could not be determined.
  bool? get isSecured => switch (tier) {
        WifiSecurityTier.unknown => null,
        WifiSecurityTier.open || WifiSecurityTier.oweTransition => false,
        _ => true,
      };

  /// Adds this access point's cipher caveats to a label built elsewhere:
  /// "TKIP still accepted" when a TKIP cipher is offered, otherwise "WPA also
  /// accepted" when a legacy WPA group is. The resolver rebuilds labels from
  /// the negotiated type, and without this it would drop those caveats.
  String annotate(String base) =>
      _annotate(base, tkip: offersTkip, legacyWpa: offersLegacyWpa);

  /// Unknown-capabilities sentinel, used when no access point matched the
  /// current BSSID or the platform cannot scan at all.
  static const unknown = CapabilityParse(
    tier: WifiSecurityTier.unknown,
    label: 'Unknown',
    cipher: 'Unknown',
    pmf: PmfState.unknown,
    raw: '',
  );
}

String _annotate(String base, {required bool tkip, required bool legacyWpa}) {
  if (tkip) return '$base, TKIP still accepted';
  if (legacyWpa) return '$base, WPA also accepted';
  return base;
}

/// One grade: the tier, its label, the credential family, and the PMF state
/// the standard requires of that suite (null when it requires none).
typedef _Grade = ({
  WifiSecurityTier tier,
  String label,
  AdvertisedAuth auth,
  PmfState? impliedPmf,
});

_Grade _graded(
  WifiSecurityTier tier,
  String label,
  AdvertisedAuth auth, [
  PmfState? impliedPmf,
]) =>
    (tier: tier, label: label, auth: auth, impliedPmf: impliedPmf);

/// One `[PROTOCOL-SUITES-CIPHERS]` group, e.g. `[RSN-PSK+SAE-CCMP]`.
class _SecurityGroup {
  const _SecurityGroup(this.protocol, this.suites, this.ciphers);

  /// Splits the text after the protocol into its suite list and its cipher
  /// list.
  ///
  /// Each list is joined with '+', and the two are separated by '-'. But
  /// names on both sides contain '-' as well (PSK-SHA256, WAPI-PSK,
  /// CCMP-128), so a plain split on '-' breaks them apart. Every cipher name
  /// starts with a known prefix and no suite name does, so the cipher list is
  /// the tail after the leftmost '-' from which every name is a cipher.
  factory _SecurityGroup.parse(String protocol, String body) {
    var rest = body;
    // wpa_supplicant (Android 7) appends "-preauth" when the access point
    // supports RSN pre-authentication. It is neither a suite nor a cipher.
    const preauth = '-preauth';
    if (rest.endsWith(preauth)) {
      rest = rest.substring(0, rest.length - preauth.length);
    }
    // A group whose suite list could not be read prints its ciphers alone.
    if (_isCipherList(rest)) {
      return _SecurityGroup(protocol, const [], rest.split('+'));
    }
    for (var i = rest.indexOf('-'); i != -1; i = rest.indexOf('-', i + 1)) {
      final tail = rest.substring(i + 1);
      if (_isCipherList(tail)) {
        return _SecurityGroup(
            protocol, _names(rest.substring(0, i)), tail.split('+'));
      }
    }
    // No cipher list at all: Android 7's gscan results print "[WPA2-PSK]".
    return _SecurityGroup(protocol, _names(rest), const []);
  }

  final String protocol;
  final List<String> suites;
  final List<String> ciphers;

  /// The RSN element, which means WPA2 or later. Android 10 and later print
  /// it as "[RSN-…]", plus a duplicate "[WPA2-…]" group for PSK and EAP
  /// suites; Android 7–9 printed it as "[WPA2-…]" with no RSN token at all.
  /// Both spellings count — otherwise every WPA2 network scanned on an older
  /// phone would be graded as legacy WPA.
  bool get isRsn => protocol == 'RSN' || protocol == 'WPA2';

  /// Android adds an RSN group holding only OWE_TRANSITION, with a fixed CCMP
  /// cipher, whenever the OWE Transition Mode element is present. It points
  /// at the other half of the pair. It is not this BSS's own RSN element, and
  /// its cipher is not one this BSS uses.
  bool get isOweTransitionMarker =>
      suites.length == 1 && suites.single == 'OWE_TRANSITION';

  static bool _isCipherList(String s) =>
      s.isNotEmpty && s.split('+').every(_isCipherName);

  /// Matched by prefix: Android 16 renamed CCMP to CCMP-128 and added
  /// CCMP-256 and GCMP-128, and wpa_supplicant on Android 7 wrote GCMP for
  /// GCMP-128 and NONE for no cipher. "?" is a cipher Android does not know.
  static bool _isCipherName(String s) =>
      s.startsWith('CCMP') ||
      s.startsWith('GCMP') ||
      s.startsWith('SMS4') ||
      s == 'TKIP' ||
      s == 'None' ||
      s == 'NONE' ||
      s == '?';

  static List<String> _names(String s) => [
        for (final name in s.split('+'))
          if (name.isNotEmpty) name,
      ];
}

/// Pure-Dart parsing of Android radio data. No platform calls, no plugins —
/// so every rule below is unit-testable without a device.
///
/// The capabilities string is split into its bracketed groups, and every
/// authentication suite and cipher is matched as a whole name. Substring
/// tests over the whole string changed the grade: "OWE" is inside
/// "OWE_TRANSITION", "EAP" inside "EAP_SUITE_B_192", and "TKIP" anywhere in
/// the string said nothing about which group offered it. Groups and flags come
/// in any order, and flags this parser does not know ([ESS], [IBSS], [RSNO] …)
/// are ignored.
///
/// The grading follows the Android framework's own rules
/// (`android/net/wifi/util/ScanResultUtil.java`) where they describe the
/// access point, and the capabilities format history in
/// docs/android-wifi-platform-facts (section A7) where Android releases
/// print the same access point differently.
class WifiCapabilityParser {
  const WifiCapabilityParser();

  static final _bracketed = RegExp(r'\[([^\[\]]*)\]');

  /// Protocols whose group carries authentication suites. "None" and "?" are
  /// what Android prints for a protocol it could not name: such a group still
  /// means the network is not open.
  static const _securityProtocols = {
    'WPA',
    'WPA2',
    'RSN',
    'OSEN',
    'WAPI',
    'None',
    '?',
  };

  /// Pre-shared key, with its fast-transition and SHA-256/SHA-384 variants.
  static const _pskSuites = {
    'PSK',
    'FT/PSK',
    'PSK-SHA256',
    'PSK-SHA384',
    'FT/PSK-SHA384',
  };

  /// SAE (WPA3-Personal), with its fast-transition and extended-key variants.
  static const _saeSuites = {'SAE', 'FT/SAE', 'SAE_EXT_KEY', 'FT/SAE_EXT_KEY'};

  /// 802.1X. "EAP" and "EAP-SHA256" are the names before Android 12, and
  /// wpa_supplicant's on Android 7; "EAP/SHA1" and "EAP/SHA256" are the names
  /// from Android 12 on. FILS suites are matched by their "EAP-FILS-" prefix.
  static const _eapSuites = {
    'EAP',
    'EAP/SHA1',
    'EAP-SHA256',
    'EAP/SHA256',
    'FT/EAP',
    'EAP-FT-SHA384',
    'EAP-SUITE-B',
  };

  /// WPA3-Enterprise 192-bit. Android prints EAP_SUITE_B_192; wpa_supplicant
  /// on Android 7 printed EAP-SUITE-B-192.
  static const _suiteB192Suites = {
    'EAP_SUITE_B_192',
    'SUITE_B_192',
    'EAP-SUITE-B-192',
  };

  static bool _isEapSuite(String s) =>
      _eapSuites.contains(s) || s.startsWith('EAP-FILS-');

  /// Parses an Android `ScanResult.capabilities` string, e.g.
  /// `[RSN-PSK+SAE-CCMP][ESS][MFPC]`.
  ///
  /// [sdkInt] is the Android API level of the device that produced the
  /// string. It only matters for management-frame protection. Android 14
  /// (API 34) and later print `[MFPR]` and `[MFPC]` whenever the access point
  /// sets them, so there a missing flag means PMF is absent. Android 12–13
  /// print them only sometimes and Android 7–11 never do, so unless the level
  /// is known to be 34 or more, a missing flag means PMF is unknown.
  static CapabilityParse parse(String capabilities, {int? sdkInt}) {
    final c = capabilities.trim();
    if (c.isEmpty) return CapabilityParse.unknown;

    final groups = <_SecurityGroup>[];
    var sawToken = false;
    var mfpRequired = false;
    var mfpCapable = false;
    var hasWep = false;
    var wps = false;
    for (final match in _bracketed.allMatches(c)) {
      sawToken = true;
      final token = match.group(1)!;
      final dash = token.indexOf('-');
      final protocol = dash == -1 ? token : token.substring(0, dash);
      if (_securityProtocols.contains(protocol)) {
        groups.add(_SecurityGroup.parse(
            protocol, dash == -1 ? '' : token.substring(dash + 1)));
      } else if (token == 'MFPR') {
        mfpRequired = true;
      } else if (token == 'MFPC') {
        mfpCapable = true;
      } else if (token == 'WEP') {
        hasWep = true;
      } else if (token.startsWith('WPS')) {
        wps = true;
      }
      // Anything else ([ESS], [IBSS], [RSNO], [P2P], [HS20] …) describes the
      // network's shape, not its security.
    }

    // Not a capabilities string at all. Calling it open would be a verdict
    // drawn from nothing.
    if (!sawToken) {
      return CapabilityParse(
        tier: WifiSecurityTier.unknown,
        label: 'Unknown (unreadable capabilities)',
        cipher: 'Unknown',
        pmf: PmfState.unknown,
        raw: c,
      );
    }

    final rsn = [
      for (final g in groups)
        if (g.isRsn && !g.isOweTransitionMarker) g,
    ];
    final wpa1 = [
      for (final g in groups)
        if (g.protocol == 'WPA') g,
    ];
    final rsnSuites = {for (final g in rsn) ...g.suites};
    final wpaSuites = {for (final g in wpa1) ...g.suites};
    final allSuites = {for (final g in groups) ...g.suites};
    final rsnCiphers = {for (final g in rsn) ...g.ciphers};
    final ciphers = {
      for (final g in groups)
        if (!g.isOweTransitionMarker) ...g.ciphers,
    };

    final rsnPsk = rsnSuites.any(_pskSuites.contains);
    final rsnSae = rsnSuites.any(_saeSuites.contains);
    final rsnEap = rsnSuites.any(_isEapSuite);
    final rsnSuiteB = rsnSuites.any(_suiteB192Suites.contains);
    final wpaPsk = wpaSuites.any(_pskSuites.contains);
    final wpaEap = wpaSuites.any(_isEapSuite);
    final osen = allSuites.contains('OSEN') ||
        groups.any((group) => group.protocol == 'OSEN');
    final offersTkip = ciphers.contains('TKIP');
    final offersLegacyWpa = wpaPsk || wpaEap;
    // TKIP is broken whatever suite sits in front of it, so an RSN element
    // whose only pairwise cipher is TKIP is legacy, not WPA2.
    final rsnTkipOnly =
        rsnCiphers.isNotEmpty && rsnCiphers.every((x) => x == 'TKIP');
    final pmfFlagsReliable = sdkInt != null && sdkInt >= 34;

    _Grade rsnGrade(
      WifiSecurityTier tier,
      String base,
      AdvertisedAuth auth, [
      PmfState? impliedPmf,
    ]) =>
        rsnTkipOnly
            ? _graded(WifiSecurityTier.wpa, '$base with TKIP only — legacy',
                auth, impliedPmf)
            : _graded(
                tier,
                _annotate(base, tkip: offersTkip, legacyWpa: offersLegacyWpa),
                auth,
                impliedPmf,
              );

    String enterpriseLabel() {
      final sha1 = rsnSuites.contains('EAP/SHA1') || rsnSuites.contains('EAP');
      final sha256 =
          rsnSuites.contains('EAP/SHA256') || rsnSuites.contains('EAP-SHA256');
      // Android's own WPA3-Enterprise rules. Only mode: the SHA-256 suite
      // alone, PMF required. Transition mode: both suites, PMF capable but
      // not required. Neither allows TKIP.
      if (sha256 && !sha1 && !offersTkip && mfpRequired && mfpCapable) {
        return 'WPA3-Enterprise';
      }
      if (sha1 && sha256 && !offersTkip && !mfpRequired && mfpCapable) {
        return 'WPA3-Enterprise (transition)';
      }
      // The SHA-256 suite is on offer, but this Android release may simply
      // not have printed the PMF flags, so either version fits.
      if (sha256 &&
          !offersTkip &&
          !mfpRequired &&
          !mfpCapable &&
          !pmfFlagsReliable) {
        return 'WPA2/WPA3-Enterprise (802.1X)';
      }
      return 'WPA2-Enterprise (802.1X)';
    }

    // Order matters: the most specific suite wins first, or every
    // transition-mode network is mislabelled.
    _Grade grade() {
      // WAPI is its own protocol family and never shares a BSS with WPA/RSN.
      if (allSuites.contains('WAPI-PSK')) {
        return _graded(
            WifiSecurityTier.wapi, 'WAPI-PSK', AdvertisedAuth.other);
      }
      if (allSuites.contains('WAPI-CERT')) {
        return _graded(
            WifiSecurityTier.wapi, 'WAPI-CERT', AdvertisedAuth.other);
      }
      // The OWE suite in this BSS's own RSN group means it encrypts. That
      // includes the hidden half of a transition pair, which carries the
      // transition element as well and so also prints an OWE_TRANSITION group.
      // The standard requires PMF for OWE.
      if (rsnSuites.contains('OWE')) {
        return _graded(WifiSecurityTier.owe, 'Enhanced Open (OWE)',
            AdvertisedAuth.other, PmfState.requiredByAp);
      }
      // 192-bit mode requires PMF by the standard. Offered beside a plain
      // EAP suite, the plain one is what a client may fall back to.
      if (rsnSuiteB && !rsnEap) {
        return rsnGrade(
          WifiSecurityTier.enterprise192,
          'WPA3-Enterprise 192-bit',
          AdvertisedAuth.enterprise,
          PmfState.requiredByAp,
        );
      }
      // Android 8–9 drop suites they do not know and default an empty list
      // to EAP, so an SAE-only or OWE access point reads as EAP there. Stock
      // releases that old cannot join either, so this mostly mislabels
      // nearby networks, and nothing in the string tells the cases apart.
      if (rsnEap) {
        return rsnGrade(WifiSecurityTier.enterprise, enterpriseLabel(),
            AdvertisedAuth.enterprise);
      }
      // A PSK-capable attacker can still force the WPA2 path, so a transition
      // BSS is NOT scored as full WPA3. WPA3 requires a transition BSS to at
      // least offer PMF, and an SAE-only BSS to require it.
      if (rsnPsk && rsnSae) {
        return rsnGrade(WifiSecurityTier.wpa2wpa3, 'WPA2/WPA3 transition',
            AdvertisedAuth.personal, PmfState.capable);
      }
      if (rsnSae) {
        return rsnGrade(WifiSecurityTier.wpa3, 'WPA3-SAE',
            AdvertisedAuth.personal, PmfState.requiredByAp);
      }
      if (rsnPsk) {
        return rsnGrade(
            WifiSecurityTier.wpa2, 'WPA2-PSK', AdvertisedAuth.personal);
      }
      // Only a legacy WPA group: the protocol itself is the weakness.
      if (wpaEap) {
        return _graded(WifiSecurityTier.wpa, 'WPA-Enterprise (802.1X) — legacy',
            AdvertisedAuth.enterprise);
      }
      if (wpaPsk) {
        return _graded(
            WifiSecurityTier.wpa, 'WPA-PSK — legacy', AdvertisedAuth.personal);
      }
      // Wi-Fi Easy Connect and Passpoint sign-up carry their own AKM tokens.
      // Neither is open, and before these two rules both fell through to the
      // "none of the known tokens" branch and were graded as unencrypted.
      // They are reached only when no PSK, SAE or EAP suite is offered: a
      // router that offers DPP next to those is graded by them, the weakest
      // door it leaves open.
      if (rsnSuites.contains('DPP')) {
        return _graded(WifiSecurityTier.wpa3, 'Wi-Fi Easy Connect (DPP)',
            AdvertisedAuth.other);
      }
      if (osen) {
        return _graded(WifiSecurityTier.owe, 'OSEN (Passpoint sign-up)',
            AdvertisedAuth.other);
      }
      // The open half of an OWE transition pair. Its only group is the one
      // Android synthesises from the transition element; the BSS itself has
      // no RSN element and encrypts nothing.
      if (allSuites.contains('OWE_TRANSITION')) {
        return _graded(WifiSecurityTier.oweTransition, 'Open (OWE transition)',
            AdvertisedAuth.none);
      }
      // A WPA, RSN, OSEN or WAPI group is present, so the network is not
      // open, but none of its suites is one this parser knows (Android prints
      // "?" for those, and nothing at all for a group it could not finish
      // reading). Unknown is excluded from the score; "open" would be a
      // failure the access point never advertised.
      if (groups.isNotEmpty) {
        return _graded(WifiSecurityTier.unknown, 'Unknown (unrecognised AKM)',
            AdvertisedAuth.none);
      }
      if (hasWep) {
        return _graded(WifiSecurityTier.wep, 'WEP — broken', AdvertisedAuth.none);
      }
      // Android's own isScanResultForOpenNetwork definition: no WPA, RSN,
      // OSEN or WAPI group and no WEP. This is the branch the old hardcoded
      // 'WPA2/WPA3' literal could never reach.
      return _graded(
          WifiSecurityTier.open, 'Open — unencrypted', AdvertisedAuth.none);
    }

    final result = grade();

    // The flags are a reading of the access point's RSN capabilities, so they
    // win. Without them, the standard still fixes PMF for some suites; past
    // that, only a release that always prints the flags makes their absence
    // a measurement.
    final pmf = mfpRequired
        ? PmfState.requiredByAp
        : mfpCapable
            ? PmfState.capable
            : result.impliedPmf ??
                (pmfFlagsReliable ? PmfState.absent : PmfState.unknown);

    final cipher = switch (result.tier) {
      WifiSecurityTier.unknown => 'Unknown',
      // The CCMP in an OWE_TRANSITION group is written in by Android; the
      // open BSS it describes encrypts nothing.
      WifiSecurityTier.open || WifiSecurityTier.oweTransition => 'None',
      WifiSecurityTier.wep => 'WEP (RC4)',
      _ => _strongestCipher(ciphers),
    };

    return CapabilityParse(
      tier: result.tier,
      label: result.label,
      cipher: cipher,
      pmf: pmf,
      raw: c,
      wps: wps,
      auth: result.auth,
      offersTkip: offersTkip,
      offersLegacyWpa: offersLegacyWpa,
      oweTransitionMode: allSuites.contains('OWE_TRANSITION'),
    );
  }

  /// Reads the strongest pairwise cipher out of the groups, the one a current
  /// device would negotiate. Never invented: with no cipher token at all the
  /// answer is "Unknown".
  static String _strongestCipher(Set<String> ciphers) {
    if (ciphers.contains('GCMP-256')) return 'GCMP-256';
    if (ciphers.contains('CCMP-256')) return 'CCMP-256';
    if (ciphers.contains('GCMP-128') || ciphers.contains('GCMP')) {
      return 'GCMP-128';
    }
    if (ciphers.contains('CCMP-128') || ciphers.contains('CCMP')) {
      return 'CCMP (AES-128)';
    }
    if (ciphers.contains('SMS4')) return 'SMS4';
    // A newer CCMP, GCMP or SMS4 name than this table knows is quoted as
    // printed rather than guessed at.
    for (final name in ciphers) {
      if (name.startsWith('CCMP') ||
          name.startsWith('GCMP') ||
          name.startsWith('SMS4')) {
        return name;
      }
    }
    if (ciphers.contains('TKIP')) return 'TKIP (deprecated)';
    return 'Unknown';
  }

  /// Converts a primary-channel frequency in MHz to its band label, or null
  /// when the frequency falls outside every band Android defines.
  static String? bandOf(int frequencyMhz) {
    final f = frequencyMhz;
    if (f >= 2412 && f <= 2484) return '2.4 GHz';
    if (f >= 5160 && f <= 5885) return '5 GHz';
    if (f == 5935 || (f >= 5955 && f <= 7115)) return '6 GHz';
    if (f >= 58320 && f <= 70200) return '60 GHz';
    return null;
  }

  /// Converts a primary-channel frequency in MHz to a channel number, exactly
  /// as `ScanResult.convertFrequencyMhzToChannelIfSupported` does. Returns
  /// null for anything unsupported — never channel 0.
  ///
  /// Order matters: 2484 breaks the 2.4 GHz formula and 5935 sits between the
  /// 5 GHz and 6 GHz ranges, so both are tested before their ranges.
  static int? channelOf(int frequencyMhz) {
    final f = frequencyMhz;
    if (f == 2484) return 14;
    if (f >= 2412 && f <= 2484) return (f - 2412) ~/ 5 + 1;
    if (f >= 5160 && f <= 5885) return (f - 5160) ~/ 5 + 32;
    if (f == 5935) return 2;
    if (f >= 5955 && f <= 7115) return (f - 5955) ~/ 5 + 1;
    return null;
  }

  /// Android's documented signal-quality bands for an RSSI in dBm.
  static String signalQualityOf(int dbm) {
    if (dbm >= -30) return 'Excellent';
    if (dbm >= -67) return 'Very good';
    if (dbm >= -70) return 'Okay';
    if (dbm >= -80) return 'Weak';
    return 'Unusable';
  }
}
