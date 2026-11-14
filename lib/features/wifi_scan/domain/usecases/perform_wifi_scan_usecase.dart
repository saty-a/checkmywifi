import 'package:dartz/dartz.dart';
import 'package:injectable/injectable.dart';

import '../../../../core/error/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/scan_result.dart';
import '../repositories/wifi_scan_repository.dart';

@lazySingleton
class PerformWifiScanUseCase implements UseCase<ScanResult, NoParams> {
  const PerformWifiScanUseCase(this._repository);

  final WifiScanRepository _repository;

  @override
  Future<Either<Failure, ScanResult>> call(NoParams params) =>
      _repository.performFullScan();
}
