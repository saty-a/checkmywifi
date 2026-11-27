import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/common/widgets/gradient_button.dart';
import '../../../../core/config/router/app_router.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../bloc/onboarding_bloc.dart';
import '../widgets/onboarding_step_network_analysis.dart';
import '../widgets/onboarding_step_permission.dart';
import '../widgets/onboarding_step_safety_score.dart';
import '../widgets/onboarding_step_secure_connection.dart';

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _pageController = PageController();

  static const _pages = <Widget>[
    OnboardingStepSafetyScore(),
    OnboardingStepSecureConnection(),
    OnboardingStepNetworkAnalysis(),
    OnboardingStepPermission(),
  ];

  /// The permission step is last and owns its own controls, because its label
  /// depends on the live permission state.
  static const _permissionPageIndex = 3;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _animateToPage(int index) {
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<OnboardingBloc, OnboardingState>(
      listener: (context, state) {
        if (state is OnboardingInProgress) {
          _animateToPage(state.pageIndex);
        } else if (state is OnboardingComplete) {
          context.go(AppRoutes.home);
        }
      },
      builder: (context, state) {
        final pageIndex =
            state is OnboardingInProgress ? state.pageIndex : _permissionPageIndex;
        final onPermissionStep = pageIndex == _permissionPageIndex;

        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                // Skip jumps to the permission step rather than out of
                // onboarding: the tour is optional, the permission ask is not.
                Align(
                  alignment: Alignment.topRight,
                  child: onPermissionStep
                      ? const SizedBox(height: 48)
                      : TextButton(
                          onPressed: () => context
                              .read<OnboardingBloc>()
                              .add(const OnboardingJumpedToPermission()),
                          child: Text(
                            AppStrings.onboardingSkip,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: AppColors.textSecondary),
                          ),
                        ),
                ),

                // Page content
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    physics: const NeverScrollableScrollPhysics(),
                    children: _pages,
                  ),
                ),

                // Step dots
                _StepIndicator(
                  total: _pages.length,
                  current: pageIndex,
                ),
                const SizedBox(height: 16),

                // CTA — only on the explanatory steps. The permission step
                // renders its own actions (grant / open settings / continue),
                // so there is never a "Get Started" that skips the ask.
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 0, 28, 32),
                  child: onPermissionStep
                      ? const SizedBox.shrink()
                      : GradientButton(
                          label: AppStrings.onboardingNext,
                          onPressed: () => context
                              .read<OnboardingBloc>()
                              .add(const OnboardingNextPage()),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({required this.total, required this.current});

  final int total;
  final int current;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(total, (i) {
        final isActive = i == current;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: isActive ? 24 : 8,
          height: 8,
          decoration: BoxDecoration(
            color: isActive ? AppColors.safeGreen : AppColors.containerHighest,
            borderRadius: BorderRadius.circular(4),
          ),
        );
      }),
    );
  }
}
