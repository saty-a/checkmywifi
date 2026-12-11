import '../../wifi_scan/domain/entities/security_verdict.dart';
import '../domain/entities/scan_history_entry.dart';

/// Averages and trend over the stored scans.
///
/// Entries that recorded no score are skipped rather than counted as zero, and
/// the trend is only computed once there are enough scored entries to split
/// into a recent and an earlier half — below that it stays null and the gauge
/// says there is no trend to report.
///
/// Kept apart from the page so the arithmetic, and the rule that "best" never
/// names a network the scan judged not secure, can be tested without building
/// a widget.
class HistoryStats {
  const HistoryStats({
    required this.averageScore,
    required this.trendPoints,
    required this.scoredCount,
    required this.best,
  });

  factory HistoryStats.from(List<ScanHistoryEntry> entries) {
    final scored = entries.where((e) => e.score != null).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    if (scored.isEmpty) {
      return const HistoryStats(
        averageScore: null,
        trendPoints: null,
        scoredCount: 0,
        best: null,
      );
    }

    final average = _mean(scored).round();

    // "Best" never names a network the scan judged not secure, whatever its
    // score: a good average does not cancel an open or intercepted network.
    // A confirmed verdict outranks an unconfirmed or unrecorded one, and the
    // score breaks ties within a rank.
    final candidates =
        scored.where((e) => e.verdict != VerdictLevel.notSecure).toList();
    final best = candidates.isEmpty
        ? null
        : candidates.reduce((a, b) {
            final byRank = _rankOf(a.verdict).compareTo(_rankOf(b.verdict));
            if (byRank != 0) return byRank > 0 ? a : b;
            return a.score! >= b.score! ? a : b;
          });

    // Fewer than four scored scans cannot support a trend: two halves of one
    // sample each is noise, and a single entry has nothing to compare against.
    int? trend;
    if (scored.length >= minimumTrendSamples) {
      final half = scored.length ~/ 2;
      final recent = _mean(scored.take(half).toList());
      final older = _mean(scored.skip(half).toList());
      trend = (recent - older).round();
    }

    return HistoryStats(
      averageScore: average,
      trendPoints: trend,
      scoredCount: scored.length,
      best: best,
    );
  }

  static const int minimumTrendSamples = 4;

  /// Mean of the recorded scores, or null when no stored scan carries one.
  final int? averageScore;

  /// Recent-half average minus earlier-half average, in score points. Null
  /// below [minimumTrendSamples] scored scans.
  final int? trendPoints;

  /// How many stored scans recorded a score.
  final int scoredCount;

  /// The scored entry to feature, or null when every scored entry was judged
  /// not secure (or none recorded a score).
  final ScanHistoryEntry? best;

  static int _rankOf(VerdictLevel? verdict) => switch (verdict) {
        VerdictLevel.secure => 3,
        VerdictLevel.caution => 2,
        VerdictLevel.inconclusive || null => 1,
        VerdictLevel.notSecure => 0,
      };

  static double _mean(List<ScanHistoryEntry> entries) =>
      entries.map((e) => e.score!).reduce((a, b) => a + b) / entries.length;
}
