import 'package:flutter/material.dart';

import '../../../core/constants/app_strings.dart';

/// How a stored scan's timestamp is worded in the history list and the detail
/// sheet.
///
/// Calendar dates and clock times come from [MaterialLocalizations], which
/// ships with Flutter, so they follow the device's locale without adding a
/// formatting package. The reference time is a parameter rather than read
/// inside, so the wording can be tested against a fixed clock.
abstract final class HistoryTimeFormat {
  /// "Just now", "5m ago" or "3h ago" for a scan from the last day; null for
  /// anything older, which the caller shows as a calendar date instead.
  ///
  /// A timestamp later than [now] means the device clock was moved back after
  /// the scan. The real elapsed time is then unknown rather than negative, so
  /// it reads "Just now" instead of "-3m ago".
  static String? relative(DateTime timestamp, DateTime now) {
    final elapsed = now.difference(timestamp);
    if (elapsed < const Duration(minutes: 1)) return AppStrings.historyJustNow;
    if (elapsed < const Duration(hours: 1)) {
      return AppStrings.historyMinutesAgo(elapsed.inMinutes);
    }
    if (elapsed < const Duration(days: 1)) {
      return AppStrings.historyHoursAgo(elapsed.inHours);
    }
    return null;
  }

  /// The list row's label: relative within the last day, otherwise the
  /// calendar date, e.g. "Dec 11, 2026".
  static String short(
    DateTime timestamp,
    DateTime now,
    MaterialLocalizations localizations,
  ) =>
      relative(timestamp, now) ??
      localizations.formatShortDate(timestamp.toLocal());

  /// The detail sheet's label: the date and the minute it was recorded, e.g.
  /// "Dec 11, 2026 at 2:03 PM", instead of `DateTime.toString()` with its
  /// microseconds.
  static String full(
    DateTime timestamp,
    MaterialLocalizations localizations, {
    required bool alwaysUse24HourFormat,
  }) {
    final local = timestamp.toLocal();
    return AppStrings.historyRecordedAt(
      localizations.formatShortDate(local),
      localizations.formatTimeOfDay(
        TimeOfDay.fromDateTime(local),
        alwaysUse24HourFormat: alwaysUse24HourFormat,
      ),
    );
  }
}
