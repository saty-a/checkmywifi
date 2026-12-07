import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'onboarding_event.dart';
part 'onboarding_state.dart';

const _kOnboardingCompleteKey = 'onboarding_complete';
const _kTotalPages = 4;

/// Index of the step that asks for the real location permission. It is the
/// last page, and it is the one page "Skip" cannot jump past: skipping the
/// tour lands here rather than silently finishing, because the permission is
/// the only thing onboarding actually needs an answer to.
const _kPermissionPageIndex = _kTotalPages - 1;

@injectable
class OnboardingBloc extends Bloc<OnboardingEvent, OnboardingState> {
  OnboardingBloc(this._prefs) : super(const OnboardingInProgress()) {
    on<OnboardingNextPage>(_onNextPage);
    on<OnboardingPreviousPage>(_onPreviousPage);
    on<OnboardingJumpedToPermission>(_onJumpedToPermission);
    on<OnboardingSkipped>(_onSkipped);
    on<OnboardingCompleted>(_onCompleted);
  }

  final SharedPreferences _prefs;

  void _onNextPage(OnboardingNextPage event, Emitter<OnboardingState> emit) {
    // Guarded: after OnboardingComplete the state is no longer InProgress, and
    // a second tap on the CTA used to throw on the cast while go('/home') was
    // still in flight.
    if (state case OnboardingInProgress(:final pageIndex)) {
      if (pageIndex < _kTotalPages - 1) {
        emit(OnboardingInProgress(pageIndex: pageIndex + 1));
      } else {
        add(const OnboardingCompleted());
      }
    }
  }

  void _onPreviousPage(
      OnboardingPreviousPage event, Emitter<OnboardingState> emit) {
    if (state case OnboardingInProgress(:final pageIndex)) {
      if (pageIndex > 0) {
        emit(OnboardingInProgress(pageIndex: pageIndex - 1));
      }
    }
  }

  void _onJumpedToPermission(
      OnboardingJumpedToPermission event, Emitter<OnboardingState> emit) {
    if (state case OnboardingInProgress(:final pageIndex)) {
      if (pageIndex != _kPermissionPageIndex) {
        emit(const OnboardingInProgress(pageIndex: _kPermissionPageIndex));
      }
    }
  }

  /// "Continue Without It" on the permission step.
  ///
  /// Marks onboarding as seen and nothing else. No permission result is
  /// recorded, because none was obtained — the scan screens read the live
  /// permission state themselves and say what is missing when the answer is
  /// no.
  Future<void> _onSkipped(
      OnboardingSkipped event, Emitter<OnboardingState> emit) async {
    await _prefs.setBool(_kOnboardingCompleteKey, true);
    emit(const OnboardingComplete());
  }

  Future<void> _onCompleted(
      OnboardingCompleted event, Emitter<OnboardingState> emit) async {
    await _prefs.setBool(_kOnboardingCompleteKey, true);
    emit(const OnboardingComplete());
  }
}
