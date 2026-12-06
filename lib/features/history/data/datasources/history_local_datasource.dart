import 'dart:convert';
import 'dart:developer' as developer;

import 'package:injectable/injectable.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/error/exceptions.dart';
import '../models/scan_history_model.dart';

const _kHistoryKey = 'scan_history';
const _kMaxEntries = 50;

/// Reads and writes scan history from [SharedPreferences] as a JSON list.
@lazySingleton
class HistoryLocalDataSource {
  const HistoryLocalDataSource(this._prefs);

  final SharedPreferences _prefs;

  /// Decodes per entry so one bad record cannot destroy the other forty-nine.
  ///
  /// Entries that will not decode — an older schema, a null where a String was
  /// expected, a truncated write — are dropped and the surviving list is
  /// written back, so the corruption heals itself instead of leaving the
  /// History tab permanently broken with no way out.
  Future<List<ScanHistoryModel>> getScanHistory() async {
    final raw = _prefs.getString(_kHistoryKey);
    if (raw == null) return const [];

    final List<dynamic> list;
    try {
      list = jsonDecode(raw) as List<dynamic>;
    } catch (e) {
      // The container itself is unreadable, so there is nothing to salvage.
      await _prefs.remove(_kHistoryKey);
      throw CacheException(
          'Scan history was unreadable and has been reset: $e');
    }

    final survivors = <ScanHistoryModel>[];
    var dropped = 0;
    for (final element in list) {
      try {
        survivors.add(
            ScanHistoryModel.fromJson(element as Map<String, dynamic>));
      } catch (_) {
        dropped++;
      }
    }

    if (dropped > 0) {
      developer.log(
        'Dropped $dropped unreadable scan history ${dropped == 1 ? 'entry' : 'entries'} '
        'of ${list.length}; rewriting the ${survivors.length} that survived.',
        name: 'HistoryLocalDataSource',
      );
      await _write(survivors);
    }

    return survivors;
  }

  /// Reads first, then writes, so a read failure can never truncate what is
  /// already stored — and reports the real cause rather than relabelling a read
  /// error as a write error.
  Future<void> saveScanEntry(ScanHistoryModel entry) async {
    final List<ScanHistoryModel> existing;
    try {
      existing = await getScanHistory();
    } on CacheException {
      rethrow;
    } catch (e) {
      throw CacheException('Failed to read scan history before saving: $e');
    }

    try {
      final updated = [entry, ...existing];
      // Keep only the most recent entries
      final trimmed = updated.length > _kMaxEntries
          ? updated.sublist(0, _kMaxEntries)
          : updated;
      await _write(trimmed);
    } catch (e) {
      throw CacheException('Failed to save scan entry: $e');
    }
  }

  Future<void> clearHistory() async {
    try {
      await _prefs.remove(_kHistoryKey);
    } catch (e) {
      throw CacheException('Failed to clear scan history: $e');
    }
  }

  Future<void> _write(List<ScanHistoryModel> entries) => _prefs.setString(
        _kHistoryKey,
        jsonEncode(entries.map((e) => e.toJson()).toList()),
      );
}
