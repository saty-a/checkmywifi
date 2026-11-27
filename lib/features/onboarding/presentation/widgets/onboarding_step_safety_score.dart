import 'package:flutter/material.dart';

import '../../../../core/common/widgets/score_circle_widget.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';

/// Onboarding Step 1 — displays an animated safety score with color legend.
class OnboardingStepSafetyScore extends StatelessWidget {
  const OnboardingStepSafetyScore({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const ScoreCircleWidget(score: 94, size: 200, strokeWidth: 14),
          const SizedBox(height: 12),
          // The circle above is a drawing, not a measurement — say so, so it
          // cannot be mistaken for a reading taken from this device.
          Text(
            'Example score — nothing has been measured yet',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
            textAlign: TextAlign.center,
          ),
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
          const SizedBox(height: 32),
          const _ScoreLegend(),
        ],
      ),
    );
  }
}

class _ScoreLegend extends StatelessWidget {
  const _ScoreLegend();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _LegendItem(color: AppColors.safeGreen, label: 'Safe'),
        const SizedBox(width: 20),
        _LegendItem(color: AppColors.riskyAmber, label: 'Risky'),
        const SizedBox(width: 20),
        _LegendItem(color: AppColors.dangerRed, label: 'Dangerous'),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.5),
                blurRadius: 6,
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textSecondary,
                letterSpacing: 0.5,
              ),
        ),
      ],
    );
  }
}
