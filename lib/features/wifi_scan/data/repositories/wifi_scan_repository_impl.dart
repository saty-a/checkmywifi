import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:injectable/injectable.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../domain/entities/scan_result.dart';
import '../../domain/repositories/wifi_scan_repository.dart';
import '../../domain/usecases/calculate_security_score_usecase.dart';
import '../../domain/usecases/evaluate_security_verdict.dart';
import '../datasources/wifi_scan_service.dart';

/// The whole measurement must finish inside this, whatever any single probe
/// does. Each probe has its own timeout, but nothing else in the app puts a
/// deadline on the set of them: without this, one stalled read leaves the
/// dashboard on "Scanning…" forever with no state ever emitted and no retry.
///
/// It must exceed everything the service bounds itself: binding to the Wi-Fi
/// (up to 4 seconds), the measurement (20) and the release (4). A shorter
/// deadline would discard a scan that was about to finish normally.
const _kScanDeadline = Duration(seconds: 30);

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

      return scoreResult.fold<Either<Failure, ScanResult>>(
        Left.new,
        (score) => Right(ScanResult(
          wifiInfo: measurement.wifiInfo,
          checks: measurement.checks,
          score: score,
          // Decided from the findings, not from the score: an average can
          // hide the one failure that matters.
          verdict: EvaluateSecurityVerdict.evaluate(
            checks: measurement.checks,
            wifiInfo: measurement.wifiInfo,
          ),
          timestamp: DateTime.now(),
        )),
      );
    } on TimeoutException {
      // Every probe has its own budget, so what stalled is usually a read on
      // the phone itself, not the network: the message must not blame either.
      return Left(ScanFailure(
          'The scan did not finish in time, so nothing from it can be '
          'trusted. Something on this phone or this network stalled. Try '
          'again.'));
    } on ScanException catch (e) {
      return Left(ScanFailure(e.message));
    } catch (e) {
      return Left(ScanFailure('Scan failed: $e'));
    }
  }
}
