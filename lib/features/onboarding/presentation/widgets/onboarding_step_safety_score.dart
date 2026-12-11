import 'package:flutter/material.dart';

import '../../../../core/common/widgets/glass_card.dart';
import '../../../../core/common/widgets/score_circle_widget.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../wifi_scan/domain/entities/security_verdict.dart';
import '../../../wifi_scan/presentation/verdict_copy.dart';

/// Onboarding Step 1 — the four answers a scan can give.
///
/// It teaches the verdict levels, in the words, colours and icons the
/// dashboard will use, because the verdict is the answer. A Safe/Risky/
/// Dangerous legend for score bands used to stand here, and it taught users
/// to read an average as the answer — the average that once called a network
/// intercepting TLS "Safe" at 85. The example score is kept small and
/// neutral, and it says it is an example.
class OnboardingStepSafetyScore extends StatelessWidget {
  const OnboardingStepSafetyScore({super.key});

  @override
  Widget build(BuildContext context) {
    // Centred when it fits, scrollable when a small screen or a large text
    // size makes it taller than the page.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const _VerdictLegend(),
              const SizedBox(height: 28),
              Text(
                AppStrings.onboarding1Title,
                style: Theme.of(context).textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                AppStrings.onboarding1Body,
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              const _ExampleScore(),
            ],
          ),
        ),
      ),
    );
  }
}

/// The four verdict levels, each with its chip word, icon, colour and one
/// line saying what it means.
class _VerdictLegend extends StatelessWidget {
  const _VerdictLegend();

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          for (final (index, level) in VerdictLevel.values.indexed) ...[
            if (index > 0) const SizedBox(height: 14),
            _VerdictRow(level: level),
          ],
        ],
      ),
    );
  }
}

class _VerdictRow extends StatelessWidget {
  const _VerdictRow({required this.level});

  final VerdictLevel level;

  @override
  Widget build(BuildContext context) {
    final color = VerdictCopy.color(level);
    final text = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(VerdictCopy.icon(level), color: color, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                VerdictCopy.chip(level),
                style: text.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                VerdictCopy.meaning(level),
                style: text.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A small, neutral example score with a caption that says what it is. The
/// ring takes no band colour: a drawing is not a measurement, and the score
/// is detail behind the answer rather than the answer itself.
class _ExampleScore extends StatelessWidget {
  const _ExampleScore();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const ScoreCircleWidget(score: 94, size: 64, strokeWidth: 6),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            AppStrings.scoreExampleCaption,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
        ),
      ],
    );
  }
}
