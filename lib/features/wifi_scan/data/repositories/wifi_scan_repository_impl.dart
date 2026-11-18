import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:injectable/injectable.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../domain/entities/scan_result.dart';
import '../../domain/repositories/wifi_scan_repository.dart';
import '../../domain/usecases/calculate_security_score_usecase.dart';
import '../datasources/wifi_scan_service.dart';

/// The whole measurement must finish inside this, whatever any single probe
/// does. Each probe has its own timeout, but nothing else in the app puts a
/// deadline on the set of them: without this, one stalled read leaves the
/// dashboard on "Scanning…" forever with no state ever emitted and no retry.
const _kScanDeadline = Duration(seconds: 20);

@LazySingleton(as: WifiScanRepository)
class WifiScanRepositoryImpl implements WifiScanRepository {
  const WifiScanRepositoryImpl(
    this._service,
    this._scoreUseCase,
  );

  final WifiScanService _service;
  final CalculateSecurityScoreUseCase _scoreUseCase;

  /// Every path resolves to an [Either] — including the one where a probe
  /// never comes back.
  @override
  Future<Either<Failure, ScanResult>> performFullScan() async {
    try {
      final measurement = await _service.measure().timeout(_kScanDeadline);

      final scoreResult = await _scoreUseCase(
        ScoreParams(checks: measurement.checks),
      );

      return scoreResult.fold(
        Left.new,
        (score) => Right(ScanResult(
          wifiInfo: measurement.wifiInfo,
          checks: measurement.checks,
          score: score,
          timestamp: DateTime.now(),
        )),
      );
    } on TimeoutException {
      return Left(ScanFailure(
          'The scan did not finish within ${_kScanDeadline.inSeconds} '
          'seconds. This network accepted the connections but never answered '
          'them, which is itself worth knowing. Try again.'));
    } on ScanException catch (e) {
      return Left(ScanFailure(e.message));
    } catch (e) {
      return Left(ScanFailure('Scan failed: $e'));
    }
  }
}
