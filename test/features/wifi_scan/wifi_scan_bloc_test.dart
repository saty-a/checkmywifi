import 'package:bloc_test/bloc_test.dart';
import 'package:checkmywifi/core/error/failures.dart';
import 'package:checkmywifi/core/usecases/usecase.dart';
import 'package:checkmywifi/features/history/domain/entities/scan_history_entry.dart';
import 'package:checkmywifi/features/history/domain/usecases/save_scan_result_usecase.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_permission.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_result.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_check.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_verdict.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/domain/repositories/scan_permission_gate.dart';
import 'package:checkmywifi/features/wifi_scan/domain/usecases/perform_wifi_scan_usecase.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockPerformWifiScanUseCase extends Mock
    implements PerformWifiScanUseCase {}

class MockSaveScanResultUseCase extends Mock
    implements SaveScanResultUseCase {}

class MockScanPermissionGate extends Mock implements ScanPermissionGate {}

void main() {
  late MockPerformWifiScanUseCase mockPerformScan;
  late MockSaveScanResultUseCase mockSaveResult;
  late MockScanPermissionGate mockPermissions;

  const denied = ScanPermission(
    granted: false,
    problem: ScanPermissionProblem.denied,
    missing: [ScanPermissionKind.location],
  );

  /// [identified] false is the shape where the OS disclosed nothing that
  /// names the network: no SSID, no BSSID, and no address either.
  ScanResult scanResultAt(DateTime timestamp, {bool identified = true}) =>
      ScanResult(
        wifiInfo: WifiInfo(
          ssid: identified ? 'TestNet' : null,
          bssid: identified ? 'aa:bb:cc:dd:ee:ff' : null,
          ipAddress: identified ? '192.168.1.1' : null,
          securityType: 'WPA3-SAE',
          isSecured: true,
          securityTier: WifiSecurityTier.wpa3,
        ),
        checks: const [
          SecurityCheck(
            kind: SecurityCheckKind.tls,
            name: 'TLS Certificate',
            status: SecurityCheckStatus.passed,
            detail: 'Certificate valid',
          ),
        ],
        score: const SecurityScore(
          value: 95,
          measuredWeight: 15,
          totalWeight: 100,
          unmeasured: [],
        ),
        verdict: const SecurityVerdict(
          level: VerdictLevel.secure,
          reasons: [],
        ),
        timestamp: timestamp,
      );

  final fakeScanResult = scanResultAt(DateTime(2025));

  WifiScanBloc buildBloc() =>
      WifiScanBloc(mockPerformScan, mockSaveResult, mockPermissions);

  setUpAll(() {
    registerFallbackValue(const NoParams());
    registerFallbackValue(ScanHistoryEntry(
      id: '0',
      timestamp: DateTime(2025),
    ));
  });

  setUp(() {
    mockPerformScan = MockPerformWifiScanUseCase();
    mockSaveResult = MockSaveScanResultUseCase();
    mockPermissions = MockScanPermissionGate();
    when(() => mockPermissions.read())
        .thenAnswer((_) async => const ScanPermission.granted());
    when(() => mockPermissions.request())
        .thenAnswer((_) async => const ScanPermission.granted());
  });

  group('WifiScanBloc', () {
    blocTest<WifiScanBloc, WifiScanState>(
      'emits [InProgress, Success] when scan succeeds and history saves',
      build: () {
        when(() => mockPerformScan(any()))
            .thenAnswer((_) async => Right(fakeScanResult));
        when(() => mockSaveResult(any()))
            .thenAnswer((_) async => const Right(null));
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'surfaces a history save failure instead of discarding it',
      build: () {
        when(() => mockPerformScan(any()))
            .thenAnswer((_) async => Right(fakeScanResult));
        when(() => mockSaveResult(any()))
            .thenAnswer((_) async => const Left(CacheFailure('disk full')));
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historyWarning: 'disk full'),
      ],
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'does not write a second history entry for the same access point '
      'inside the duplicate window',
      build: () {
        when(() => mockPerformScan(any()))
            .thenAnswer((_) async => Right(fakeScanResult));
        when(() => mockSaveResult(any()))
            .thenAnswer((_) async => const Right(null));
        return buildBloc();
      },
      act: (bloc) async {
        bloc.add(const WifiScanStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const WifiScanStarted());
      },
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult),
      ],
      verify: (_) => verify(() => mockSaveResult(any())).called(1),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'always persists when the OS disclosed no network identity, because '
      'two different networks would otherwise share one dedupe key',
      build: () {
        // No SSID and no BSSID: on Android that is `<unknown ssid>` plus the
        // redacted 02:00:00:00:00:00, and on iOS a missing entitlement.
        when(() => mockPerformScan(any())).thenAnswer((_) async =>
            Right(scanResultAt(DateTime(2025), identified: false)));
        when(() => mockSaveResult(any()))
            .thenAnswer((_) async => const Right(null));
        return buildBloc();
      },
      act: (bloc) async {
        bloc.add(const WifiScanStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const WifiScanStarted());
      },
      verify: (_) => verify(() => mockSaveResult(any())).called(2),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'emits [InProgress, Failure] when scan fails',
      build: () {
        when(() => mockPerformScan(any()))
            .thenAnswer((_) async => const Left(ScanFailure('no wifi')));
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      expect: () => [
        const WifiScanInProgress(),
        const WifiScanFailure('no wifi'),
      ],
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'a refused permission narrows the scan instead of cancelling it',
      build: () {
        when(() => mockPermissions.request()).thenAnswer((_) async => denied);
        when(() => mockPerformScan(any()))
            .thenAnswer((_) async => Right(fakeScanResult));
        when(() => mockSaveResult(any()))
            .thenAnswer((_) async => const Right(null));
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanPermissionRequested()),
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(
          fakeScanResult,
          permission: denied,
          historySaved: true,
        ),
      ],
      verify: (_) {
        verify(() => mockPermissions.request()).called(1);
        verify(() => mockPerformScan(any())).called(1);
      },
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'WifiScanPermissionRequested fires the real prompt; WifiScanStarted '
      'only reads the current state',
      build: () {
        when(() => mockPerformScan(any()))
            .thenAnswer((_) async => Right(fakeScanResult));
        when(() => mockSaveResult(any()))
            .thenAnswer((_) async => const Right(null));
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      verify: (_) {
        verify(() => mockPermissions.read()).called(1);
        verifyNever(() => mockPermissions.request());
      },
    );
  });
}
