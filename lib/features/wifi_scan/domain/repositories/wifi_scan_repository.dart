import 'package:dartz/dartz.dart';

import '../../../../core/error/failures.dart';
import '../entities/scan_result.dart';

/// Abstract contract for WiFi scanning operations.
///
/// One method, because there is one real path. `getWifiInfo()` and
/// `runSecurityChecks()` were removed: they had no callers and their error
/// handling had already drifted away from the live path, which is how a
/// repository starts lying about what it does.
abstract interface class WifiScanRepository {
  Future<Either<Failure, ScanResult>> performFullScan();
}
