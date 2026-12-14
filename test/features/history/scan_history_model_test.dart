import 'dart:convert';

import 'package:checkmywifi/features/history/data/models/scan_history_model.dart';
import 'package:checkmywifi/features/history/domain/entities/scan_history_entry.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_verdict.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final timestamp = DateTime(2026, 12, 11, 14, 3);

  /// An entry as the current build writes it, with every field recorded.
  ScanHistoryModel current({
    String? ssid = 'HomeNet',
    String? securityType = 'WPA3-SAE',
    int? score = 88,
    VerdictLevel? verdict = VerdictLevel.secure,
  }) =>
      ScanHistoryModel(
        id: '1',
        timestamp: timestamp,
        ssid: ssid,
        bssid: 'aa:bb:cc:dd:ee:ff',
        securityType: securityType,
        score: score,
        verdict: verdict,
        ipAddress: '192.168.1.20',
        band: '5 GHz',
        channel: 36,
        signalDbm: -54,
        checksPassed: 5,
        checksFailed: 1,
        checksUnavailable: 2,
      );

  /// What the build before the rewrite stored: no `checksUnavailable` key, the
  /// two fabricated values, and a score and tally computed from invented
  /// passes.
  Map<String, dynamic> legacyJson({
    String ssid = 'Unknown Network',
    String securityType = 'WPA2/WPA3',
  }) =>
      {
        'id': 'old-1',
        'timestamp': timestamp.toIso8601String(),
        'ssid': ssid,
        'securityType': securityType,
        'score': 92,
        'ipAddress': '192.168.1.20',
        'checksPassed': 6,
        'checksFailed': 0,
      };

  /// Through real JSON text, the way SharedPreferences stores it.
  ScanHistoryModel roundTrip(ScanHistoryModel model) =>
      ScanHistoryModel.fromJson(
        jsonDecode(jsonEncode(model.toJson())) as Map<String, dynamic>,
      );

  group('round trip', () {
    for (final verdict in <VerdictLevel?>[...VerdictLevel.values, null]) {
      test('keeps every field with verdict ${verdict?.name ?? 'absent'}', () {
        final original = current(verdict: verdict);
        expect(roundTrip(original), original);
      });
    }

    test('stores the verdict by its enum name, and null when absent', () {
      expect(current(verdict: VerdictLevel.notSecure).toJson()['verdict'],
          'notSecure');
      expect(current(verdict: null).toJson()['verdict'], isNull);
    });

    test('keeps an unmeasured score null rather than zero', () {
      final decoded = roundTrip(current(score: null, verdict: null));
      expect(decoded.score, isNull);
      expect(decoded.verdict, isNull);
    });
  });

  group('verdict decoding', () {
    final cases = <(Object?, VerdictLevel?)>[
      ('secure', VerdictLevel.secure),
      ('caution', VerdictLevel.caution),
      ('notSecure', VerdictLevel.notSecure),
      ('inconclusive', VerdictLevel.inconclusive),
      // A level a later build added, read back by this one.
      ('compromised', null),
      ('NotSecure', null),
      ('Safe', null),
      ('', null),
      (2, null),
      (true, null),
      (null, null),
    ];

    for (final (raw, expected) in cases) {
      test('${jsonEncode(raw)} decodes to ${expected?.name}', () {
        final json = current().toJson()..['verdict'] = raw;
        expect(ScanHistoryModel.fromJson(json).verdict, expected);
      });
    }

    test('a missing key decodes to null', () {
      final json = current().toJson()..remove('verdict');
      expect(ScanHistoryModel.fromJson(json).verdict, isNull);
    });
  });

  group('entries from the build before the rewrite', () {
    test('lose the fabricated values and everything computed from them', () {
      final entry = ScanHistoryModel.fromJson(legacyJson());

      expect(entry.ssid, isNull);
      expect(entry.securityType, isNull);
      expect(entry.score, isNull);
      expect(entry.verdict, isNull);
      expect(entry.checksPassed, 0);
      expect(entry.checksFailed, 0);
      expect(entry.checksUnavailable, 0);
      expect(entry.checksMeasured, 0);
    });

    test('keep the fields that build did read', () {
      final entry = ScanHistoryModel.fromJson(legacyJson());

      expect(entry.id, 'old-1');
      expect(entry.timestamp, timestamp);
      expect(entry.ipAddress, '192.168.1.20');
    });

    test('keep a real network name, but still lose the invented score', () {
      final entry = ScanHistoryModel.fromJson(legacyJson(ssid: 'CafeNet'));

      expect(entry.ssid, 'CafeNet');
      expect(entry.score, isNull);
      expect(entry.checksPassed, 0);
    });

    test('stay clean once a later save rewrites them in the current schema',
        () {
      final once = ScanHistoryModel.fromJson(legacyJson());
      expect(roundTrip(once), once);
    });
  });

  group('current-schema entries are never mistaken for legacy ones', () {
    test('a network genuinely named "Unknown Network" keeps its name, score '
        'and tallies', () {
      final original = current(ssid: 'Unknown Network');
      final decoded = roundTrip(original);

      expect(decoded.ssid, 'Unknown Network');
      expect(decoded.score, 88);
      expect(decoded.checksPassed, 5);
      expect(decoded.checksFailed, 1);
      expect(decoded, original);
    });

    test('a security label that reads "WPA2/WPA3" is kept', () {
      final decoded = roundTrip(current(securityType: 'WPA2/WPA3'));
      expect(decoded.securityType, 'WPA2/WPA3');
    });

    test('an entry written before the verdict existed keeps its real score',
        () {
      // The committed build wrote checksUnavailable but no verdict.
      final json = current(verdict: null).toJson()..remove('verdict');
      final decoded = ScanHistoryModel.fromJson(json);

      expect(decoded.score, 88);
      expect(decoded.verdict, isNull);
      expect(decoded.checksPassed, 5);
    });
  });

  group('tolerant decoding', () {
    test('throws when the timestamp is missing or unparseable', () {
      for (final bad in <Object?>[null, '', 'yesterday', 12]) {
        final json = current().toJson()..['timestamp'] = bad;
        expect(() => ScanHistoryModel.fromJson(json), throwsFormatException,
            reason: 'timestamp ${jsonEncode(bad)}');
      }
    });

    test('reads numbers written as doubles or strings', () {
      final json = current().toJson()
        ..['score'] = 87.6
        ..['channel'] = '36';
      final decoded = ScanHistoryModel.fromJson(json);

      expect(decoded.score, 88);
      expect(decoded.channel, 36);
    });
  });

  group('unavailable checks by cause', () {
    const byCause = UnavailableCounts(unmeasurable: 1, blocked: 1);

    ScanHistoryModel withCounts(UnavailableCounts? counts) =>
        ScanHistoryModel.fromEntity(ScanHistoryEntry(
          id: '1',
          timestamp: timestamp,
          checksUnavailable: 2,
          unavailableByCause: counts,
        ));

    test('survive a round trip', () {
      final decoded = roundTrip(withCounts(byCause));

      expect(decoded.unavailableByCause, byCause);
      expect(decoded.checksUnavailable, 2);
    });

    test('are absent from entries that stored the total alone, which keep '
        'that total', () {
      final decoded = roundTrip(current());

      expect(decoded.unavailableByCause, isNull);
      expect(decoded.checksUnavailable, 2);
      expect(current().toJson().containsKey('unavailableByCause'), isFalse);
    });

    test('are dropped when they do not add up to the total, or are not '
        'counts', () {
      for (final bad in <Object?>[
        {'unmeasurable': 1},
        {'unmeasurable': 3, 'blocked': -1},
        'two',
        [1, 1],
      ]) {
        final json = withCounts(byCause).toJson()
          ..['unavailableByCause'] = bad;
        final decoded = ScanHistoryModel.fromJson(json);

        expect(decoded.unavailableByCause, isNull,
            reason: jsonEncode(bad));
        expect(decoded.checksUnavailable, 2);
      }
    });
  });
}
