import 'package:dartz/dartz.dart';
import 'package:injectable/injectable.dart';

import '../../../../core/error/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/scan_history_entry.dart';
import '../repositories/history_repository.dart';

@lazySingleton
class SaveScanResultUseCase implements UseCase<void, ScanHistoryEntry> {
  const SaveScanResultUseCase(this._repository);

  final HistoryRepository _repository;

  @override
  Future<Either<Failure, void>> call(ScanHistoryEntry params) =>
      _repository.saveScanEntry(params);
}
