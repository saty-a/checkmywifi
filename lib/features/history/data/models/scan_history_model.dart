import '../../../wifi_scan/domain/entities/security_verdict.dart';
import '../../domain/entities/scan_history_entry.dart';

/// The fabricated security type every entry written before the real radio read
/// carried. It was a literal, not a measurement, so it decodes to null.
const _kFabricatedSecurityType = 'WPA2/WPA3';

/// The placeholder the old data source wrote into the SSID field when the
/// device would not disclose a name. It was never a network name.
const _kFabricatedSsid = 'Unknown Network';

/// A key every entry written since the rewrite carries and the build before it
/// never wrote. That build had no notion of a check that could not run — it
/// recorded a pass instead — so an entry without this key comes from the build
/// that fabricated its results.
const _kCurrentSchemaKey = 'checksUnavailable';

/// JSON-serialisable model for [ScanHistoryEntry].
class ScanHistoryModel extends ScanHistoryEntry {
  const ScanHistoryModel({
    required super.id,
    required super.timestamp,
    super.ssid,
    super.bssid,
    super.securityType,
    super.score,
    super.verdict,
    super.ipAddress,
    super.band,
    super.channel,
    super.signalDbm,
    super.checksPassed,
    super.checksFailed,
    super.checksUnavailable,
    super.unavailableByCause,
  });

  /// Tolerant of entries written by the old schema.
  ///
  /// Only the timestamp is load-bearing: without it the entry cannot be
  /// ordered or trended, so an unparseable one throws and the data source skips
  /// that single record instead of losing all fifty. Every other field decodes
  /// to null or zero when it is absent or of the wrong type.
  ///
  /// Entries from the build before the rewrite are recognised by their schema,
  /// not by their values. The two values that build fabricated are mapped back
  /// to null, because an entry that says "WPA2/WPA3" never measured anything.
  /// Its score and tallies go too: they were computed from the same invented
  /// passes, and kept they would still feed the average, the trend and "Best
  /// Connection". Matching on values alone would also erase real data written
  /// since: a network genuinely named "Unknown Network", or a security label
  /// that happens to read "WPA2/WPA3".
  factory ScanHistoryModel.fromJson(Map<String, dynamic> json) {
    final timestamp = DateTime.tryParse(_string(json['timestamp']) ?? '');
    if (timestamp == null) {
      throw const FormatException('Scan history entry has no usable timestamp.');
    }

    final legacy = !json.containsKey(_kCurrentSchemaKey);
    final ssid = _string(json['ssid']);
    final securityType = _string(json['securityType']);

    final checksUnavailable = _int(json['checksUnavailable']) ?? 0;

    return ScanHistoryModel(
      id: _string(json['id']) ?? timestamp.millisecondsSinceEpoch.toString(),
      timestamp: timestamp,
      ssid: legacy && ssid == _kFabricatedSsid ? null : ssid,
      bssid: _string(json['bssid']),
      securityType: legacy && securityType == _kFabricatedSecurityType
          ? null
          : securityType,
      score: legacy ? null : _int(json['score']),
      verdict: _verdict(json['verdict']),
      ipAddress: _string(json['ipAddress']),
      band: _string(json['band']),
      channel: _int(json['channel']),
      signalDbm: _int(json['signalDbm']),
      // A legacy tally counted invented passes, so it records no checks at
      // all; a zero tally is hidden by the UI rather than printed.
      checksPassed: legacy ? 0 : _int(json['checksPassed']) ?? 0,
      checksFailed: legacy ? 0 : _int(json['checksFailed']) ?? 0,
      checksUnavailable: checksUnavailable,
      unavailableByCause:
          _unavailableByCause(json['unavailableByCause'], checksUnavailable),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'ssid': ssid,
        'bssid': bssid,
        'securityType': securityType,
        'score': score,
        'verdict': verdict?.name,
        'ipAddress': ipAddress,
        'band': band,
        'channel': channel,
        'signalDbm': signalDbm,
        'checksPassed': checksPassed,
        'checksFailed': checksFailed,
        'checksUnavailable': checksUnavailable,
        // Left out when unknown, so an entry read from the older schema is
        // written back as it was found.
        if (unavailableByCause case final counts?)
          'unavailableByCause': {
            'unmeasurable': counts.unmeasurable,
            'unconfirmed': counts.unconfirmed,
            'notOverWifi': counts.notOverWifi,
            'blocked': counts.blocked,
          },
      };

  factory ScanHistoryModel.fromEntity(ScanHistoryEntry entry) {
    return ScanHistoryModel(
      id: entry.id,
      timestamp: entry.timestamp,
      ssid: entry.ssid,
      bssid: entry.bssid,
      securityType: entry.securityType,
      score: entry.score,
      verdict: entry.verdict,
      ipAddress: entry.ipAddress,
      band: entry.band,
      channel: entry.channel,
      signalDbm: entry.signalDbm,
      checksPassed: entry.checksPassed,
      checksFailed: entry.checksFailed,
      checksUnavailable: entry.checksUnavailable,
      unavailableByCause: entry.unavailableByCause,
    );
  }

  /// The split by cause, or null when the entry has none it can trust: older
  /// entries stored the total alone, and a split that is malformed, negative
  /// or does not add up to [total] is dropped in favour of that total.
  static UnavailableCounts? _unavailableByCause(Object? value, int total) {
    if (value is! Map) return null;
    final unmeasurable = _int(value['unmeasurable']) ?? 0;
    final unconfirmed = _int(value['unconfirmed']) ?? 0;
    final notOverWifi = _int(value['notOverWifi']) ?? 0;
    final blocked = _int(value['blocked']) ?? 0;
    if (unmeasurable < 0 || unconfirmed < 0 || notOverWifi < 0 || blocked < 0) {
      return null;
    }
    final counts = UnavailableCounts(
      unmeasurable: unmeasurable,
      unconfirmed: unconfirmed,
      notOverWifi: notOverWifi,
      blocked: blocked,
    );
    return counts.total == total ? counts : null;
  }

  static String? _string(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Absent in entries written before the verdict existed, and unknown names
  /// (a future level read by an older build) decode to null rather than to a
  /// guess.
  static VerdictLevel? _verdict(Object? value) =>
      value is String ? VerdictLevel.values.asNameMap()[value] : null;

  static int? _int(Object? value) => switch (value) {
        final int v => v,
        final num v => v.round(),
        final String v => int.tryParse(v),
        _ => null,
      };
}
