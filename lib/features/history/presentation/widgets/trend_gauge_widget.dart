import 'package:flutter/material.dart';

import '../../../../core/common/widgets/score_circle_widget.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';

/// Trend section: average score of the stored scans plus a trend badge.
///
/// Both figures come from the saved entries and nothing else. Entries with no
/// recorded score are skipped by the caller rather than counted as zero, and
/// [trendPoints] is null when there are too few scored scans to split into a
/// recent and an earlier half — in that case the badge says so instead of
/// claiming a direction the data cannot support.
///
/// The ring is drawn in a neutral colour, never a score-band green, amber or
/// red. An average is not a verdict: it blends secure scans with ones the app
/// judged not secure, so colouring it would hand the user an answer no scan
/// ever gave.
class TrendGaugeWidget extends StatelessWidget {
  const TrendGaugeWidget({
    super.key,
    required this.averageScore,
    required this.trendPoints,
    required this.scoredEntryCount,
  });

  /// Mean of the recorded scores, or null when no stored scan carries one.
  final int? averageScore;

  /// Recent-half average minus earlier-half average, in score points — not a
  /// percentage of anything. Null when the sample is too small to judge.
  final int? trendPoints;

  /// How many stored scans actually recorded a score.
  final int scoredEntryCount;

  /// The line under the ring. It names the scans the average was taken
  /// over, never every stored scan: "3 scans recorded" above a list of five
  /// read as an undercount, because the list also shows the unscored ones.
  /// A function so a test can read it: the ring paints its number in a
  /// Google font, which a widget test cannot load.
  @visibleForTesting
  static String captionFor({
    required int? averageScore,
    required int scoredEntryCount,
  }) =>
      averageScore == null
          ? AppStrings.historyScoreUnavailable
          : AppStrings.historyAverageOfScored(scoredEntryCount);

  @override
  Widget build(BuildContext context) {
    final average = averageScore;
    final points = trendPoints;

    // Three real directions plus "not enough data"; a flat trend is not an
    // improvement, so it never gets the green up-arrow.
    final (IconData icon, Color color, String label) = switch (points) {
      null => (
          Icons.trending_flat_rounded,
          AppColors.textSecondary,
          AppStrings.historyTrendUnavailable,
        ),
      final p when p > 0 => (
          Icons.trending_up_rounded,
          AppColors.safeGreen,
          AppStrings.historyTrendUp(p),
        ),
      final p when p < 0 => (
          Icons.trending_down_rounded,
          AppColors.dangerRed,
          AppStrings.historyTrendDown(p.abs()),
        ),
      _ => (
          Icons.trending_flat_rounded,
          AppColors.textSecondary,
          AppStrings.historyTrendFlat,
        ),
    };

    return Row(
      children: [
        if (average == null)
          const _UnscoredCircle(size: 100, strokeWidth: 10)
        else
          ScoreCircleWidget(
            score: average,
            size: 100,
            strokeWidth: 10,
            color: AppColors.textSecondary,
          ),
        const SizedBox(width: 20),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: color, size: 16),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        label,
                        style:
                            Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: color,
                                  fontWeight: FontWeight.w700,
                                ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                captionFor(
                  averageScore: average,
                  scoredEntryCount: scoredEntryCount,
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Grey ring with an em dash, for when no stored scan recorded a score.
///
/// Deliberately not a [ScoreCircleWidget] with a zero: a zero would be read as
/// a measured, maximally dangerous verdict.
class _UnscoredCircle extends StatelessWidget {
  const _UnscoredCircle({required this.size, required this.strokeWidth});

  final double size;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: 1,
              strokeWidth: strokeWidth,
              color: AppColors.containerHighest,
              backgroundColor: AppColors.containerHighest,
            ),
          ),
          Text(
            AppStrings.dashboardScorePlaceholder,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w800,
                ),
          ),
        ],
      ),
    );
  }
}
