part of 'onboarding_bloc.dart';

sealed class OnboardingEvent extends Equatable {
  const OnboardingEvent();
}

final class OnboardingNextPage extends OnboardingEvent {
  const OnboardingNextPage();
  @override
  List<Object?> get props => [];
}

final class OnboardingPreviousPage extends OnboardingEvent {
  const OnboardingPreviousPage();
  @override
  List<Object?> get props => [];
}

/// Raised by the "Skip Onboarding" action on the explanatory steps. It jumps
/// to the permission step instead of leaving onboarding, so the tour can be
/// skipped but the permission ask cannot be silently bypassed.
final class OnboardingJumpedToPermission extends OnboardingEvent {
  const OnboardingJumpedToPermission();
  @override
  List<Object?> get props => [];
}

/// Raised by "Continue Without It" on the permission step. Finishes onboarding
/// without claiming any permission was granted.
final class OnboardingSkipped extends OnboardingEvent {
  const OnboardingSkipped();
  @override
  List<Object?> get props => [];
}

final class OnboardingCompleted extends OnboardingEvent {
  const OnboardingCompleted();
  @override
  List<Object?> get props => [];
}
