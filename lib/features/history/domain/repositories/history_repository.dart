import 'package:dartz/dartz.dart';

import '../../../../core/error/failures.dart';
import '../entities/scan_history_entry.dart';

/// Abstract contract for the history persistence layer.
abstract interface class HistoryRepository {
  Future<Either<Failure, List<ScanHistoryEntry>>> getScanHistory();
  Future<Either<Failure, void>> saveScanEntry(ScanHistoryEntry entry);
  Future<Either<Failure, void>> clearHistory();
}
