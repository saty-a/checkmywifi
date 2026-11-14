import 'entities/wifi_info.dart';

/// Tokens appended by wpa_supplicant that are not security groups.
const _kMfpRequired = '[MFPR]';
const _kMfpCapable = '[MFPC]';

/// The result of parsing one Android `ScanResult.capabilities` flag string.
///
/// Nothing here is guessed: every field is read out of the tokens the radio
/// driver reported. When the string is empty or carries an AKM Android itself
/// does not recognise, the tier is [WifiSecurityTier.unknown] and callers must
/// neither credit nor penalise it.
class CapabilityParse {
  const CapabilityParse({
    required this.tier,
    required this.label,
    required this.cipher,
    required this.pmf,
    required this.raw,
  });

  /// Graded security tier, for scoring.
  final WifiSecurityTier tier;

  /// Human-readable security type, e.g. "WPA2-PSK" or "Open — unencrypted".
  final String label;

  /// The cipher token actually present, e.g. "CCMP (AES-128)". Never invented:
  /// consumer WPA2/WPA3-Personal is CCMP-128, not "AES-256".
  final String cipher;

  /// Management-frame protection, read from [MFPR]/[MFPC]. An absent PMF is
  /// what makes deauth-driven evil-twin attacks work, so it is worth reporting
  /// on its own — but it is not the security type.
  final PmfState pmf;

  /// The untouched capabilities string, so a detail line can quote it.
  final String raw;

  /// True when the link is encrypted, false when it is open, null when the
  /// capabilities could not be read at all.
  bool? get isSecured => switch (tier) {
        WifiSecurityTier.unknown => null,
        WifiSecurityTier.open || WifiSecurityTier.oweTransition => false,
        _ => true,
      };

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

/// Pure-Dart parsing of Android radio data. No platform calls, no plugins —
/// so every rule below is unit-testable without a device.
///
/// The security rules are transcribed from the Android framework's own parser,
/// `android/net/wifi/util/ScanResultUtil.java`, and match on TOKENS with
/// `contains()` — never on whole-string equality, because vendors emit extra
/// flags in any order.
class WifiCapabilityParser {
  const WifiCapabilityParser();

  /// Parses an Android `ScanResult.capabilities` string, e.g.
  /// `[RSN-PSK+SAE-CCMP][ESS][MFPC]`.
  static CapabilityParse parse(String capabilities) {
    final c = capabilities.trim();
    if (c.isEmpty) return CapabilityParse.unknown;

    final pmf = c.contains(_kMfpRequired)
        ? PmfState.requiredByAp
        : c.contains(_kMfpCapable)
            ? PmfState.capable
            : PmfState.absent;

    final pmfRequired = pmf == PmfState.requiredByAp;
    final pmfCapable = pmf != PmfState.absent;
    final hasWep = c.contains('WEP');
    final hasTkip = c.contains('TKIP');

    // Order matters. A naive contains() chain in the wrong order mislabels
    // every transition-mode network, so the most specific token wins first.
    final (WifiSecurityTier tier, String label) = switch (c) {
      _ when c.contains('OWE_TRANSITION') => (
          WifiSecurityTier.oweTransition,
          'Open (OWE transition)',
        ),
      _ when c.contains('OWE') => (
          WifiSecurityTier.owe,
          'Enhanced Open (OWE)',
        ),
      _ when c.contains('WAPI-PSK') => (WifiSecurityTier.wapi, 'WAPI-PSK'),
      _ when c.contains('WAPI-CERT') => (WifiSecurityTier.wapi, 'WAPI-CERT'),
      _ when c.contains('SUITE_B_192') &&
              c.contains('RSN') &&
              !hasWep &&
              !hasTkip &&
              pmfRequired =>
        (WifiSecurityTier.enterprise192, 'WPA3-Enterprise 192-bit'),
      _ when c.contains('EAP/SHA256') &&
              !c.contains('EAP/SHA1') &&
              c.contains('RSN') &&
              !hasWep &&
              !hasTkip &&
              pmfRequired &&
              pmfCapable =>
        (WifiSecurityTier.enterprise, 'WPA3-Enterprise'),
      _ when c.contains('EAP/SHA1') &&
              c.contains('EAP/SHA256') &&
              c.contains('RSN') &&
              !hasWep &&
              !hasTkip &&
              !pmfRequired &&
              pmfCapable =>
        (WifiSecurityTier.enterprise, 'WPA3-Enterprise (transition)'),
      _ when c.contains('EAP/SHA1') ||
              c.contains('EAP/SHA256') ||
              c.contains('FT/EAP') ||
              c.contains('EAP-FILS') ||
              c.contains('EAP') =>
        (WifiSecurityTier.enterprise, 'WPA2-Enterprise (802.1X)'),
      // A PSK-capable attacker can still force the WPA2 path, so a transition
      // BSS is NOT scored as full WPA3.
      _ when c.contains('PSK') && c.contains('SAE') => (
          WifiSecurityTier.wpa2wpa3,
          'WPA2/WPA3 transition',
        ),
      _ when c.contains('SAE') => (WifiSecurityTier.wpa3, 'WPA3-SAE'),
      _ when c.contains('PSK') && !c.contains('RSN') => (
          WifiSecurityTier.wpa,
          'WPA (TKIP) — legacy',
        ),
      _ when c.contains('PSK') => (WifiSecurityTier.wpa2, 'WPA2-PSK'),
      _ when hasWep => (WifiSecurityTier.wep, 'WEP — broken'),
      _ when c.contains('?') => (
          WifiSecurityTier.unknown,
          'Unknown (unrecognised AKM)',
        ),
      // Android's own isScanResultForOpenNetwork definition: none of
      // WEP/PSK/SAE/EAP/WAPI/OWE present. This is the branch the old
      // hardcoded 'WPA2/WPA3' literal could never reach.
      _ => (WifiSecurityTier.open, 'Open — unencrypted'),
    };

    return CapabilityParse(
      tier: tier,
      label: label,
      cipher: tier == WifiSecurityTier.unknown ? 'Unknown' : _cipherOf(c),
      pmf: pmf,
      raw: c,
    );
  }

  /// Reads the cipher token out of the group. Never invented.
  static String _cipherOf(String c) {
    if (c.contains('GCMP-256')) return 'GCMP-256';
    if (c.contains('CCMP')) return 'CCMP (AES-128)';
    if (c.contains('TKIP')) return 'TKIP (deprecated)';
    if (c.contains('SMS4')) return 'SMS4';
    if (c.contains('WEP')) return 'WEP (RC4)';
    return 'None';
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
