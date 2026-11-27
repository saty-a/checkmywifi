part of 'onboarding_bloc.dart';

sealed class OnboardingState extends Equatable {
  const OnboardingState();
}

final class OnboardingInProgress extends OnboardingState {
  const OnboardingInProgress({this.pageIndex = 0});

  final int pageIndex;

  bool get isLastPage => pageIndex == _kTotalPages - 1;

  @override
  List<Object?> get props => [pageIndex];
}

final class OnboardingComplete extends OnboardingState {
  const OnboardingComplete();

  @override
  List<Object?> get props => [];
}
