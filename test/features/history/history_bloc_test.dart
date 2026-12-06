import 'package:bloc_test/bloc_test.dart';
import 'package:checkmywifi/core/error/failures.dart';
import 'package:checkmywifi/core/usecases/usecase.dart';
import 'package:checkmywifi/features/history/domain/entities/scan_history_entry.dart';
import 'package:checkmywifi/features/history/domain/usecases/clear_history_usecase.dart';
import 'package:checkmywifi/features/history/domain/usecases/get_scan_history_usecase.dart';
import 'package:checkmywifi/features/history/presentation/bloc/history_bloc.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockGetScanHistoryUseCase extends Mock
    implements GetScanHistoryUseCase {}

class MockClearHistoryUseCase extends Mock implements ClearHistoryUseCase {}

void main() {
  late MockGetScanHistoryUseCase mockUseCase;
  late MockClearHistoryUseCase mockClearUseCase;

  final fakeEntries = [
    ScanHistoryEntry(
      id: '1',
      ssid: 'HomeNet',
      securityType: 'WPA3',
      score: 92,
      timestamp: DateTime(2025),
    ),
  ];

  setUpAll(() => registerFallbackValue(const NoParams()));

  setUp(() {
    mockUseCase = MockGetScanHistoryUseCase();
    mockClearUseCase = MockClearHistoryUseCase();
  });

  group('HistoryBloc', () {
    blocTest<HistoryBloc, HistoryState>(
      'emits [Loading, Loaded] when history loads successfully',
      build: () {
        when(() => mockUseCase(any()))
            .thenAnswer((_) async => Right(fakeEntries));
        return HistoryBloc(mockUseCase, mockClearUseCase);
      },
      act: (bloc) => bloc.add(const HistoryLoadRequested()),
      expect: () => [
        const HistoryLoading(),
        HistoryLoaded(fakeEntries),
      ],
    );

    blocTest<HistoryBloc, HistoryState>(
      'emits [Loading, Failure] when history load fails',
      build: () {
        when(() => mockUseCase(any())).thenAnswer(
            (_) async => const Left(CacheFailure('disk error')));
        return HistoryBloc(mockUseCase, mockClearUseCase);
      },
      act: (bloc) => bloc.add(const HistoryLoadRequested()),
      expect: () => [
        const HistoryLoading(),
        const HistoryFailure('disk error'),
      ],
    );

    blocTest<HistoryBloc, HistoryState>(
      'emits [Loading, Loaded([], justCleared)] when the history is cleared',
      build: () {
        when(() => mockClearUseCase(any()))
            .thenAnswer((_) async => const Right(null));
        return HistoryBloc(mockUseCase, mockClearUseCase);
      },
      act: (bloc) => bloc.add(const HistoryClearRequested()),
      expect: () => [
        const HistoryLoading(),
        const HistoryLoaded(<ScanHistoryEntry>[], justCleared: true),
      ],
    );

    blocTest<HistoryBloc, HistoryState>(
      'emits [Loading, Failure] when clearing the history fails',
      build: () {
        when(() => mockClearUseCase(any())).thenAnswer(
            (_) async => const Left(CacheFailure('disk error')));
        return HistoryBloc(mockUseCase, mockClearUseCase);
      },
      act: (bloc) => bloc.add(const HistoryClearRequested()),
      expect: () => [
        const HistoryLoading(),
        const HistoryFailure('disk error'),
      ],
    );
  });
}
