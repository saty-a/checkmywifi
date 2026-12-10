import 'package:checkmywifi/features/history/presentation/history_time_format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 11, 14, 3);
  const localizations = DefaultMaterialLocalizations();

  group('relative', () {
    final cases = <(String, Duration, String?)>[
      ('the same instant', Duration.zero, 'Just now'),
      ('under a minute ago', const Duration(seconds: 59), 'Just now'),
      ('one minute ago', const Duration(minutes: 1), '1m ago'),
      ('59 minutes ago', const Duration(minutes: 59, seconds: 59), '59m ago'),
      ('one hour ago', const Duration(hours: 1), '1h ago'),
      ('just under a day ago', const Duration(hours: 23, minutes: 59), '23h ago'),
      ('a full day ago', const Duration(days: 1), null),
      // The clock was moved back after these scans were recorded.
      ('three minutes in the future', const Duration(minutes: -3), 'Just now'),
      ('two days in the future', const Duration(days: -2), 'Just now'),
    ];

    for (final (name, age, expected) in cases) {
      test(name, () {
        expect(HistoryTimeFormat.relative(now.subtract(age), now), expected);
      });
    }
  });

  group('short', () {
    test('is relative within the last day', () {
      final timestamp = now.subtract(const Duration(minutes: 5));
      expect(HistoryTimeFormat.short(timestamp, now, localizations), '5m ago');
    });

    test('is the calendar date for anything older', () {
      final timestamp = DateTime(2026, 12, 9, 8, 30);
      expect(HistoryTimeFormat.short(timestamp, now, localizations),
          'Dec 9, 2026');
    });

    test('never prints a negative age', () {
      final timestamp = now.add(const Duration(minutes: 3));
      final label = HistoryTimeFormat.short(timestamp, now, localizations);
      expect(label, 'Just now');
      expect(label, isNot(contains('-')));
    });
  });

  group('full', () {
    final timestamp = DateTime(2026, 12, 11, 14, 3, 27, 123, 456);

    test('reads as a date and a minute, without microseconds', () {
      expect(
        HistoryTimeFormat.full(timestamp, localizations,
            alwaysUse24HourFormat: false),
        'Dec 11, 2026 at 2:03 PM',
      );
    });

    test('follows the 24-hour setting', () {
      expect(
        HistoryTimeFormat.full(timestamp, localizations,
            alwaysUse24HourFormat: true),
        'Dec 11, 2026 at 14:03',
      );
    });
  });
}
