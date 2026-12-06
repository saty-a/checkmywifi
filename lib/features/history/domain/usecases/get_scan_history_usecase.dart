import 'package:dartz/dartz.dart';
import 'package:injectable/injectable.dart';

import '../../../../core/error/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/scan_history_entry.dart';
import '../repositories/history_repository.dart';

@lazySingleton
class GetScanHistoryUseCase
    implements UseCase<List<ScanHistoryEntry>, NoParams> {
  const GetScanHistoryUseCase(this._repository);

  final HistoryRepository _repository;

  @override
  Future<Either<Failure, List<ScanHistoryEntry>>> call(NoParams params) =>
      _repository.getScanHistory();
}
