import 'package:dartz/dartz.dart';
import 'package:injectable/injectable.dart';

import '../../../../core/error/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../repositories/history_repository.dart';

/// Erases every stored scan.
///
/// The app writes SSIDs, BSSIDs, IP addresses and timestamps to the device, so
/// it also has to offer a way to delete them.
@lazySingleton
class ClearHistoryUseCase implements UseCase<void, NoParams> {
  const ClearHistoryUseCase(this._repository);

  final HistoryRepository _repository;

  @override
  Future<Either<Failure, void>> call(NoParams params) =>
      _repository.clearHistory();
}
