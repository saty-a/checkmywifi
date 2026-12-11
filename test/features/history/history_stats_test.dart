import 'package:checkmywifi/features/history/domain/entities/scan_history_entry.dart';
import 'package:checkmywifi/features/history/presentation/history_stats.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_verdict.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 11, 12);
  var nextId = 0;

  /// [age] orders the entries: the stats sort by timestamp themselves, so
  /// the order of the list passed in must not matter.
  ScanHistoryEntry entry({
    int? score,
    VerdictLevel? verdict,
    int age = 0,
    String? ssid,
  }) =>
      ScanHistoryEntry(
        id: '${nextId++}',
        timestamp: now.subtract(Duration(hours: age)),
        ssid: ssid,
        score: score,
        verdict: verdict,
      );

  group('average', () {
    final cases = <(String, List<int?>, int?)>[
      ('nothing stored', [], null),
      ('no entry recorded a score', [null, null], null),
      ('one score', [70], 70),
      ('mean of the scores', [80, 90], 85),
      ('rounds half up', [80, 91], 86),
      ('skips unscored entries rather than counting them as zero',
          [100, null, null], 100),
    ];

    for (final (name, scores, expected) in cases) {
      test(name, () {
        final stats = HistoryStats.from([
          for (final (i, score) in scores.indexed) entry(score: score, age: i),
        ]);
        expect(stats.averageScore, expected);
        expect(stats.scoredCount, scores.whereType<int>().length);
      });
    }
  });

  group('trend', () {
    // Scores listed newest first.
    final cases = <(String, List<int?>, int?)>[
      ('none below four scored scans', [90, 80, 70], null),
      ('unscored entries do not count toward the four',
          [90, null, 80, null, 70], null),
      ('recent half minus earlier half', [90, 80, 60, 50], 30),
      ('falling scores give a negative trend', [50, 60, 80, 90], -30),
      ('no change gives zero', [70, 70, 70, 70], 0),
      ('an odd count puts the extra scan in the earlier half',
          [90, 90, 60, 60, 60], 30),
      ('unscored entries are skipped, not counted as zero',
          [90, null, 80, 60, null, 50], 30),
    ];

    for (final (name, newestFirst, expected) in cases) {
      test(name, () {
        final entries = [
          for (final (i, score) in newestFirst.indexed)
            entry(score: score, age: i),
        ];
        expect(HistoryStats.from(entries).trendPoints, expected);
        // Stored order must not change the answer.
        expect(HistoryStats.from(entries.reversed.toList()).trendPoints,
            expected);
      });
    }
  });

  group('best connection', () {
    test('is never a scan judged not secure, whatever its score', () {
      final stats = HistoryStats.from([
        entry(score: 100, verdict: VerdictLevel.notSecure, ssid: 'Open'),
        entry(score: 55, verdict: VerdictLevel.caution, ssid: 'Home'),
      ]);
      expect(stats.best?.ssid, 'Home');
    });

    test('is absent when every scored scan was judged not secure', () {
      final stats = HistoryStats.from([
        entry(score: 100, verdict: VerdictLevel.notSecure),
        entry(score: 90, verdict: VerdictLevel.notSecure),
        entry(verdict: VerdictLevel.secure),
      ]);
      expect(stats.best, isNull);
      // The average still describes the scores that exist.
      expect(stats.averageScore, 95);
    });

    final cases = <(String, List<(int?, VerdictLevel?, String)>, String?)>[
      (
        'a secure verdict outranks a higher-scoring caution',
        [(95, VerdictLevel.caution, 'Caution'), (70, VerdictLevel.secure, 'Secure')],
        'Secure',
      ),
      (
        'a legacy entry with no verdict ranks below a secure one',
        [(99, null, 'Legacy'), (50, VerdictLevel.secure, 'Secure')],
        'Secure',
      ),
      (
        'a legacy entry with no verdict ranks below a caution one',
        [(99, null, 'Legacy'), (40, VerdictLevel.caution, 'Caution')],
        'Caution',
      ),
      (
        'a legacy entry ranks with inconclusive, so the score decides',
        [(99, null, 'Legacy'), (80, VerdictLevel.inconclusive, 'Unsure')],
        'Legacy',
      ),
      (
        'among legacy entries the highest score wins',
        [(60, null, 'Low'), (75, null, 'High')],
        'High',
      ),
      (
        'an entry with no score is never featured',
        [(null, VerdictLevel.secure, 'Unscored'), (40, VerdictLevel.caution, 'Scored')],
        'Scored',
      ),
      (
        'a tie in rank and score goes to the most recent scan',
        [(80, VerdictLevel.secure, 'Newer'), (80, VerdictLevel.secure, 'Older')],
        'Newer',
      ),
      ('nothing stored, nothing featured', [], null),
    ];

    for (final (name, newestFirst, expected) in cases) {
      test(name, () {
        final entries = [
          for (final (i, (score, verdict, ssid)) in newestFirst.indexed)
            entry(score: score, verdict: verdict, ssid: ssid, age: i),
        ];
        expect(HistoryStats.from(entries).best?.ssid, expected);
        expect(HistoryStats.from(entries.reversed.toList()).best?.ssid,
            expected);
      });
    }
  });
}
