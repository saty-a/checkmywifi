import 'package:checkmywifi/core/error/failures.dart';
import 'package:checkmywifi/core/usecases/usecase.dart';
import 'package:checkmywifi/features/history/domain/entities/scan_history_entry.dart';
import 'package:checkmywifi/features/history/domain/repositories/history_repository.dart';
import 'package:checkmywifi/features/history/domain/usecases/get_scan_history_usecase.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockHistoryRepository extends Mock implements HistoryRepository {}

void main() {
  late MockHistoryRepository mockRepo;
  late GetScanHistoryUseCase useCase;

  final fakeEntries = [
    ScanHistoryEntry(
      id: '1',
      ssid: 'HomeNet',
      securityType: 'WPA3',
      score: 92,
      timestamp: DateTime(2025),
    ),
    ScanHistoryEntry(
      id: '2',
      ssid: 'CafeNet',
      securityType: 'Open',
      score: 30,
      timestamp: DateTime(2025, 1, 2),
    ),
  ];

  setUp(() {
    mockRepo = MockHistoryRepository();
    useCase = GetScanHistoryUseCase(mockRepo);
  });

  group('GetScanHistoryUseCase', () {
    test('returns list of entries on success', () async {
      when(() => mockRepo.getScanHistory())
          .thenAnswer((_) async => Right(fakeEntries));

      final result = await useCase(const NoParams());

      expect(result.isRight(), true);
      result.fold((_) {}, (list) => expect(list, fakeEntries));
    });

    test('returns CacheFailure on cache error', () async {
      when(() => mockRepo.getScanHistory())
          .thenAnswer((_) async => const Left(CacheFailure('read error')));

      final result = await useCase(const NoParams());

      expect(result.isLeft(), true);
      result.fold(
        (failure) => expect(failure, isA<CacheFailure>()),
        (_) {},
      );
    });
  });
}
