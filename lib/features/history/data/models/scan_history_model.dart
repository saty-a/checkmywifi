import '../../domain/entities/scan_history_entry.dart';

/// The fabricated security type every entry written before the real radio read
/// carried. It was a literal, not a measurement, so it decodes to null.
const _kFabricatedSecurityType = 'WPA2/WPA3';

/// The placeholder the old data source wrote into the SSID field when the
/// device would not disclose a name. It was never a network name.
const _kFabricatedSsid = 'Unknown Network';

/// JSON-serialisable model for [ScanHistoryEntry].
class ScanHistoryModel extends ScanHistoryEntry {
  const ScanHistoryModel({
    required super.id,
    required super.timestamp,
    super.ssid,
    super.bssid,
    super.securityType,
    super.score,
    super.ipAddress,
    super.band,
    super.channel,
    super.signalDbm,
    super.checksPassed,
    super.checksFailed,
    super.checksUnavailable,
  });

  /// Tolerant of entries written by the old schema.
  ///
  /// Only the timestamp is load-bearing: without it the entry cannot be
  /// ordered or trended, so an unparseable one throws and the data source skips
  /// that single record instead of losing all fifty. Every other field decodes
  /// to null or zero when it is absent or of the wrong type. The two values the
  /// old build fabricated are mapped back to null, because an entry that says
  /// "WPA2/WPA3" never measured anything.
  factory ScanHistoryModel.fromJson(Map<String, dynamic> json) {
    final timestamp = DateTime.tryParse(_string(json['timestamp']) ?? '');
    if (timestamp == null) {
      throw const FormatException('Scan history entry has no usable timestamp.');
    }

    final ssid = _string(json['ssid']);
    final securityType = _string(json['securityType']);

    return ScanHistoryModel(
      id: _string(json['id']) ?? timestamp.millisecondsSinceEpoch.toString(),
      timestamp: timestamp,
      ssid: ssid == _kFabricatedSsid ? null : ssid,
      bssid: _string(json['bssid']),
      securityType:
          securityType == _kFabricatedSecurityType ? null : securityType,
      score: _int(json['score']),
      ipAddress: _string(json['ipAddress']),
      band: _string(json['band']),
      channel: _int(json['channel']),
      signalDbm: _int(json['signalDbm']),
      checksPassed: _int(json['checksPassed']) ?? 0,
      checksFailed: _int(json['checksFailed']) ?? 0,
      checksUnavailable: _int(json['checksUnavailable']) ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'ssid': ssid,
        'bssid': bssid,
        'securityType': securityType,
        'score': score,
        'ipAddress': ipAddress,
        'band': band,
        'channel': channel,
        'signalDbm': signalDbm,
        'checksPassed': checksPassed,
        'checksFailed': checksFailed,
        'checksUnavailable': checksUnavailable,
      };

  factory ScanHistoryModel.fromEntity(ScanHistoryEntry entry) {
    return ScanHistoryModel(
      id: entry.id,
      timestamp: entry.timestamp,
      ssid: entry.ssid,
      bssid: entry.bssid,
      securityType: entry.securityType,
      score: entry.score,
      ipAddress: entry.ipAddress,
      band: entry.band,
      channel: entry.channel,
      signalDbm: entry.signalDbm,
      checksPassed: entry.checksPassed,
      checksFailed: entry.checksFailed,
      checksUnavailable: entry.checksUnavailable,
    );
  }

  static String? _string(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static int? _int(Object? value) => switch (value) {
        final int v => v,
        final num v => v.round(),
        final String v => int.tryParse(v),
        _ => null,
      };
}
