import 'package:bloc_test/bloc_test.dart';
import 'package:checkmywifi/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockSharedPreferences extends Mock implements SharedPreferences {}

void main() {
  late MockSharedPreferences mockPrefs;

  setUp(() {
    mockPrefs = MockSharedPreferences();
    when(() => mockPrefs.setBool(any(), any()))
        .thenAnswer((_) async => true);
  });

  group('OnboardingBloc', () {
    blocTest<OnboardingBloc, OnboardingState>(
      'starts at page 0',
      build: () => OnboardingBloc(mockPrefs),
      verify: (bloc) => expect(bloc.state, const OnboardingInProgress()),
    );

    blocTest<OnboardingBloc, OnboardingState>(
      'NextPage advances pageIndex',
      build: () => OnboardingBloc(mockPrefs),
      act: (bloc) => bloc.add(const OnboardingNextPage()),
      expect: () => [const OnboardingInProgress(pageIndex: 1)],
    );

    blocTest<OnboardingBloc, OnboardingState>(
      'NextPage on last page emits OnboardingComplete',
      build: () => OnboardingBloc(mockPrefs),
      act: (bloc) {
        bloc
          ..add(const OnboardingNextPage()) // page 1
          ..add(const OnboardingNextPage()) // page 2
          ..add(const OnboardingNextPage()) // page 3 (last)
          ..add(const OnboardingNextPage()); // triggers Completed
      },
      expect: () => [
        const OnboardingInProgress(pageIndex: 1),
        const OnboardingInProgress(pageIndex: 2),
        const OnboardingInProgress(pageIndex: 3),
        const OnboardingComplete(),
      ],
    );

    blocTest<OnboardingBloc, OnboardingState>(
      'Skip emits OnboardingComplete and saves prefs',
      build: () => OnboardingBloc(mockPrefs),
      act: (bloc) => bloc.add(const OnboardingSkipped()),
      expect: () => [const OnboardingComplete()],
      verify: (_) =>
          verify(() => mockPrefs.setBool('onboarding_complete', true))
              .called(1),
    );

    blocTest<OnboardingBloc, OnboardingState>(
      'PreviousPage does not go below page 0',
      build: () => OnboardingBloc(mockPrefs),
      act: (bloc) => bloc.add(const OnboardingPreviousPage()),
      expect: () => <OnboardingState>[],
    );
  });
}
