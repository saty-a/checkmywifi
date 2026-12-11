import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';

/// Onboarding Step 3 — pulsing radar scanning animation.
class OnboardingStepNetworkAnalysis extends StatefulWidget {
  const OnboardingStepNetworkAnalysis({super.key});

  @override
  State<OnboardingStepNetworkAnalysis> createState() =>
      _OnboardingStepNetworkAnalysisState();
}

class _OnboardingStepNetworkAnalysisState
    extends State<OnboardingStepNetworkAnalysis>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _pulseAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Centred while it fits, scrollable when it does not: a small phone or a
    // large system font leaves less height than the radar and the text need.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _pulseAnimation,
                  builder: (context, child) =>
                      _RadarWidget(pulse: _pulseAnimation.value),
                ),
              ),
              const SizedBox(height: 40),
              Text(
                AppStrings.onboarding3Title,
                style: Theme.of(context).textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                AppStrings.onboarding3Body,
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              // Names the checks instead of asserting a scan is running —
              // nothing is scanning during onboarding.
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.safeGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  AppStrings.onboarding3Checks,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.safeGreen,
                        letterSpacing: 0.5,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RadarWidget extends StatelessWidget {
  const _RadarWidget({required this.pulse});

  final double pulse;

  @override
  Widget build(BuildContext context) {
    final size = 180.0;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Outer pulse ring
          Transform.scale(
            scale: 0.8 + pulse * 0.2,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.safeGreen.withValues(alpha: (1 - pulse) * 0.4),
                  width: 1.5,
                ),
              ),
            ),
          ),
          // Mid ring
          Container(
            width: size * 0.65,
            height: size * 0.65,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: AppColors.safeGreen.withValues(alpha: 0.3),
                width: 1.5,
              ),
            ),
          ),
          // Inner circle
          Container(
            width: size * 0.35,
            height: size * 0.35,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.safeGreen.withValues(alpha: 0.1),
              border: Border.all(
                color: AppColors.safeGreen.withValues(alpha: 0.5),
                width: 1.5,
              ),
            ),
          ),
          // Center icon
          Icon(
            Icons.radar_rounded,
            color: AppColors.safeGreen,
            size: 36,
          ),
        ],
      ),
    );
  }
}
