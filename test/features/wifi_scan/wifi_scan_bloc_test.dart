import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:checkmywifi/core/constants/app_strings.dart';
import 'package:checkmywifi/core/error/failures.dart';
import 'package:checkmywifi/core/usecases/usecase.dart';
import 'package:checkmywifi/features/history/domain/entities/scan_history_entry.dart';
import 'package:checkmywifi/features/history/domain/usecases/get_scan_history_usecase.dart';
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
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockPerformWifiScanUseCase extends Mock
    implements PerformWifiScanUseCase {}

class MockSaveScanResultUseCase extends Mock
    implements SaveScanResultUseCase {}

class MockGetScanHistoryUseCase extends Mock
    implements GetScanHistoryUseCase {}

class MockScanPermissionGate extends Mock implements ScanPermissionGate {}

void main() {
  late MockPerformWifiScanUseCase mockPerformScan;
  late MockSaveScanResultUseCase mockSaveResult;
  late MockGetScanHistoryUseCase mockGetHistory;
  late MockScanPermissionGate mockPermissions;

  const denied = ScanPermission(
    granted: false,
    problem: ScanPermissionProblem.denied,
    missing: [ScanPermissionKind.location],
  );

  /// What permission_handler throws when a second request starts while the
  /// first one's dialog is still on screen.
  final requestAlreadyRunning = PlatformException(
    code: 'PermissionHandler.PermissionManager',
    message: 'A request for permissions is already running, please wait for '
        'it to finish before doing another request.',
  );

  final t0 = DateTime(2025);

  /// The bloc stores whatever score and verdict it is handed and never
  /// recomputes them, so the fixture only has to let a test vary them.
  ///
  /// Passing `ssid: null, bssid: null` is the shape where the OS disclosed
  /// nothing that names the network: on Android `<unknown ssid>` plus the
  /// redacted 02:00:00:00:00:00, and on iOS a missing entitlement.
  ScanResult scanResultAt(
    DateTime timestamp, {
    String? ssid = 'TestNet',
    String? bssid = 'aa:bb:cc:dd:ee:ff',
    String? ipAddress = '192.168.1.20',
    String? gatewayIp = '192.168.1.1',
    VerdictLevel verdict = VerdictLevel.secure,
    int? score = 100,
  }) =>
      ScanResult(
        wifiInfo: WifiInfo(
          ssid: ssid,
          bssid: bssid,
          ipAddress: ipAddress,
          gatewayIp: gatewayIp,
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
        score: score == null
            ? const SecurityScore.unmeasurable(totalWeight: 100, unmeasured: [])
            : SecurityScore(
                value: score,
                measuredWeight: 15,
                totalWeight: 100,
                unmeasured: const [],
              ),
        verdict: SecurityVerdict(level: verdict, reasons: const []),
        timestamp: timestamp,
      );

  final fakeScanResult = scanResultAt(t0);

  WifiScanBloc buildBloc() =>
      WifiScanBloc(
          mockPerformScan, mockSaveResult, mockGetHistory, mockPermissions);

  /// What History already holds when the app starts.
  void stubStoredHistory(List<ScanHistoryEntry> entries) =>
      when(() => mockGetHistory(any())).thenAnswer((_) async => Right(entries));

  /// The entry an earlier run of the app would have written for [result].
  ScanHistoryEntry entryFor(ScanResult result) => ScanHistoryEntry(
        id: result.timestamp.microsecondsSinceEpoch.toString(),
        timestamp: result.timestamp,
        ssid: result.wifiInfo.ssid,
        bssid: result.wifiInfo.bssid,
        score: result.scoreValue,
        verdict: result.verdict.level,
        ipAddress: result.wifiInfo.ipAddress,
      );

  /// Each scan returns the next result in [results].
  void stubScans(List<ScanResult> results) {
    var call = 0;
    when(() => mockPerformScan(any()))
        .thenAnswer((_) async => Right(results[call++]));
  }

  void stubSaveSucceeds() => when(() => mockSaveResult(any()))
      .thenAnswer((_) async => const Right(null));

  /// Scans run on microtasks against these mocks, so a zero-length delay is
  /// enough for one to finish before the next event is added.
  Future<void> scanTwice(WifiScanBloc bloc) async {
    bloc.add(const WifiScanStarted());
    await Future<void>.delayed(Duration.zero);
    bloc.add(const WifiScanStarted());
  }

  List<ScanHistoryEntry> savedEntries() => verify(
        () => mockSaveResult(captureAny()),
      ).captured.cast<ScanHistoryEntry>();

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
    mockGetHistory = MockGetScanHistoryUseCase();
    mockPermissions = MockScanPermissionGate();
    stubStoredHistory(const []);
    when(() => mockPermissions.read())
        .thenAnswer((_) async => const ScanPermission.granted());
    when(() => mockPermissions.request())
        .thenAnswer((_) async => const ScanPermission.granted());
  });

  group('WifiScanBloc', () {
    blocTest<WifiScanBloc, WifiScanState>(
      'emits [InProgress, Success] when scan succeeds and history saves',
      build: () {
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
      verify: (_) => expect(savedEntries().single.verdict, VerdictLevel.secure),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'surfaces a history save failure instead of discarding it',
      build: () {
        stubScans([fakeScanResult]);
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
  });

  group('history dedupe key', () {
    final base = scanResultAt(t0);

    test('is absent without an SSID or a BSSID, even when the addresses '
        'are known', () {
      final unnamed = scanResultAt(t0, ssid: null, bssid: null);
      expect(unnamed.wifiInfo.gatewayIp, isNotNull);
      expect(unnamed.wifiInfo.ipAddress, isNotNull);
      expect(WifiScanBloc.historyDedupeKey(unnamed), isNull);
    });

    final named = <(String, ScanResult)>[
      ('an SSID alone', scanResultAt(t0, bssid: null)),
      ('a BSSID alone', scanResultAt(t0, ssid: null)),
    ];
    for (final (name, result) in named) {
      test('exists for a network named by $name', () {
        expect(WifiScanBloc.historyDedupeKey(result), isNotNull);
      });
    }

    test('matches for the same network and result at another time', () {
      expect(
        WifiScanBloc.historyDedupeKey(
            scanResultAt(t0.add(const Duration(minutes: 1)))),
        WifiScanBloc.historyDedupeKey(base),
      );
    });

    final differing = <(String, ScanResult)>[
      ('verdict', scanResultAt(t0, verdict: VerdictLevel.inconclusive)),
      ('score', scanResultAt(t0, score: 85)),
      ('score, measured versus not', scanResultAt(t0, score: null)),
      ('BSSID', scanResultAt(t0, bssid: '11:22:33:44:55:66')),
      ('SSID', scanResultAt(t0, ssid: 'OtherNet')),
      ('IP address', scanResultAt(t0, ipAddress: '192.168.1.21')),
    ];
    for (final (what, result) in differing) {
      test('differs when the $what differs', () {
        expect(WifiScanBloc.historyDedupeKey(result),
            isNot(WifiScanBloc.historyDedupeKey(base)));
      });
    }

    test('tells an unmeasured score from a measured zero', () {
      expect(
        WifiScanBloc.historyDedupeKey(scanResultAt(t0, score: null)),
        isNot(WifiScanBloc.historyDedupeKey(scanResultAt(t0, score: 0))),
      );
    });
  });

  group('history dedupe across app starts', () {
    final earlier = scanResultAt(t0.subtract(const Duration(days: 1)));

    blocTest<WifiScanBloc, WifiScanState>(
      'the first scan after a start is not written when it repeats the '
      'newest stored entry, however old that entry is',
      build: () {
        stubStoredHistory([entryFor(earlier)]);
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult),
      ],
      verify: (_) => verifyNever(() => mockSaveResult(any())),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'compares with the newest entry by time, whatever order storage '
      'returns',
      build: () {
        final older = scanResultAt(t0.subtract(const Duration(days: 2)),
            verdict: VerdictLevel.caution, score: 70);
        stubStoredHistory([entryFor(older), entryFor(earlier)]);
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      verify: (_) => verifyNever(() => mockSaveResult(any())),
    );

    final changed = <(String, ScanResult)>[
      ('verdict', scanResultAt(t0, verdict: VerdictLevel.caution)),
      ('score', scanResultAt(t0, score: 85)),
      ('network', scanResultAt(t0, ssid: 'OtherNet', bssid: '11:22:33:44:55:66')),
    ];
    for (final (what, result) in changed) {
      blocTest<WifiScanBloc, WifiScanState>(
        'the first scan after a start is written when the $what differs '
        'from the newest stored entry',
        build: () {
          stubStoredHistory([entryFor(earlier)]);
          stubScans([result]);
          stubSaveSucceeds();
          return buildBloc();
        },
        act: (bloc) => bloc.add(const WifiScanStarted()),
        verify: (_) => verify(() => mockSaveResult(any())).called(1),
      );
    }

    blocTest<WifiScanBloc, WifiScanState>(
      'a first scan the user asked for through the permission prompt is '
      'written when the stored entry is outside the window',
      build: () {
        stubStoredHistory([entryFor(earlier)]);
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanPermissionRequested()),
      verify: (_) => verify(() => mockSaveResult(any())).called(1),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'a manual scan after the first is written again once the window has '
      'passed since the stored entry',
      build: () {
        stubStoredHistory([entryFor(earlier)]);
        stubScans([fakeScanResult, fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanTwice,
      verify: (_) => verify(() => mockSaveResult(any())).called(1),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'a rescan on return to the front is not written when the first scan '
      'failed and the result repeats the newest stored entry',
      build: () {
        stubStoredHistory([entryFor(earlier)]);
        var call = 0;
        when(() => mockPerformScan(any())).thenAnswer((_) async => call++ == 0
            ? const Left(ScanFailure('Not connected to Wi-Fi'))
            : Right(fakeScanResult));
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) async {
        bloc.add(const WifiScanStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const WifiScanAppResumed());
      },
      verify: (_) => verifyNever(() => mockSaveResult(any())),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'an entry from before the verdict existed matches no scan',
      build: () {
        stubStoredHistory([
          ScanHistoryEntry(
            id: '1',
            timestamp: earlier.timestamp,
            ssid: 'TestNet',
            bssid: 'aa:bb:cc:dd:ee:ff',
            ipAddress: '192.168.1.20',
            score: 100,
          ),
        ]);
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      verify: (_) => verify(() => mockSaveResult(any())).called(1),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'a history read that fails does not fail the scan, and the scan is '
      'written',
      build: () {
        when(() => mockGetHistory(any())).thenAnswer(
            (_) async => const Left(CacheFailure('History is unreadable')));
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'history is read once, not before every write',
      build: () {
        stubScans([fakeScanResult, scanResultAt(t0, score: 85)]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanTwice,
      verify: (_) => verify(() => mockGetHistory(any())).called(1),
    );

    test('the entry stores the unavailable checks by cause', () async {
      stubScans([fakeScanResult]);
      stubSaveSucceeds();
      final bloc = buildBloc()..add(const WifiScanStarted());
      await bloc.stream.firstWhere((s) => s is WifiScanSuccess);
      await bloc.close();

      final entry = savedEntries().single;
      expect(entry.unavailableByCause, const UnavailableCounts());
      expect(entry.unavailableByCause!.total, entry.checksUnavailable);
    });
  });

  group('history dedupe', () {
    blocTest<WifiScanBloc, WifiScanState>(
      'skips a second entry for the same network and result inside the '
      'window',
      build: () {
        stubScans([fakeScanResult, fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanTwice,
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult),
      ],
      verify: (_) => verify(() => mockSaveResult(any())).called(1),
    );

    final windowCases = <(String, ScanResult, int)>[
      (
        'still skips one second before the window closes',
        scanResultAt(t0.add(const Duration(minutes: 1, seconds: 59))),
        1,
      ),
      (
        'saves again once the window has passed',
        scanResultAt(t0.add(const Duration(minutes: 2))),
        2,
      ),
      (
        'saves when the verdict changed, even with the same score',
        scanResultAt(t0.add(const Duration(seconds: 30)),
            verdict: VerdictLevel.inconclusive),
        2,
      ),
      (
        'saves when the score changed, even with the same verdict',
        scanResultAt(t0.add(const Duration(seconds: 30)), score: 85),
        2,
      ),
      (
        'saves when the second scan is stamped earlier, because the clock '
            'moved back',
        scanResultAt(t0.subtract(const Duration(minutes: 1))),
        2,
      ),
    ];

    for (final (name, second, expectedSaves) in windowCases) {
      blocTest<WifiScanBloc, WifiScanState>(
        name,
        build: () {
          stubScans([fakeScanResult, second]);
          stubSaveSucceeds();
          return buildBloc();
        },
        act: scanTwice,
        verify: (_) =>
            verify(() => mockSaveResult(any())).called(expectedSaves),
      );
    }

    blocTest<WifiScanBloc, WifiScanState>(
      'records the new verdict when a rescan inside the window changed it',
      build: () {
        stubScans([
          scanResultAt(t0, verdict: VerdictLevel.inconclusive, score: 45),
          scanResultAt(t0.add(const Duration(seconds: 40))),
        ]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanTwice,
      verify: (_) => expect(
        savedEntries().map((e) => (e.verdict, e.score)).toList(),
        [(VerdictLevel.inconclusive, 45), (VerdictLevel.secure, 100)],
      ),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'never dedupes when the OS disclosed no SSID or BSSID, even with '
      'matching addresses, because two networks would share one key',
      build: () {
        final unnamed = scanResultAt(t0, ssid: null, bssid: null);
        stubScans([unnamed, unnamed]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanTwice,
      verify: (_) => verify(() => mockSaveResult(any())).called(2),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'a failed save does not arm the filter, so the next scan tries again',
      build: () {
        stubScans([fakeScanResult, fakeScanResult]);
        var call = 0;
        when(() => mockSaveResult(any())).thenAnswer((_) async =>
            call++ == 0 ? const Left(CacheFailure('disk full')) : const Right(null));
        return buildBloc();
      },
      act: scanTwice,
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historyWarning: 'disk full'),
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
    );
  });

  group('history cleared', () {
    blocTest<WifiScanBloc, WifiScanState>(
      'lets the same network and result be saved again inside the window',
      build: () {
        stubScans([fakeScanResult, fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) async {
        bloc.add(const WifiScanStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const WifiScanHistoryCleared());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const WifiScanStarted());
      },
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
      verify: (_) => verify(() => mockSaveResult(any())).called(2),
    );

    late Completer<Either<Failure, void>> pendingSave;
    blocTest<WifiScanBloc, WifiScanState>(
      'a save still in flight when the erase lands does not re-arm the '
      'filter for an entry the erase may have deleted',
      build: () {
        pendingSave = Completer<Either<Failure, void>>();
        stubScans([fakeScanResult, fakeScanResult]);
        var call = 0;
        when(() => mockSaveResult(any())).thenAnswer((_) =>
            call++ == 0 ? pendingSave.future : Future.value(const Right(null)));
        return buildBloc();
      },
      act: (bloc) async {
        bloc.add(const WifiScanStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const WifiScanHistoryCleared());
        await Future<void>.delayed(Duration.zero);
        pendingSave.complete(const Right(null));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const WifiScanStarted());
      },
      verify: (_) => verify(() => mockSaveResult(any())).called(2),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'emits nothing by itself',
      build: buildBloc,
      act: (bloc) => bloc.add(const WifiScanHistoryCleared()),
      expect: () => <WifiScanState>[],
    );
  });

  group('permissions', () {
    blocTest<WifiScanBloc, WifiScanState>(
      'a refused permission narrows the scan instead of cancelling it',
      build: () {
        when(() => mockPermissions.request()).thenAnswer((_) async => denied);
        when(() => mockPermissions.read()).thenAnswer((_) async => denied);
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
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
      'labels the scan with the status read after the prompt, not with the '
      "prompt's own answer",
      build: () {
        // "Approximate": the coarse request is granted, the precise status
        // the radio read needs is not.
        when(() => mockPermissions.request())
            .thenAnswer((_) async => const ScanPermission.granted());
        when(() => mockPermissions.read()).thenAnswer((_) async => denied);
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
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
        verifyInOrder([
          () => mockPermissions.request(),
          () => mockPermissions.read(),
        ]);
      },
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'a prompt that throws falls back to the status read and still scans',
      build: () {
        when(() => mockPermissions.request()).thenThrow(requestAlreadyRunning);
        when(() => mockPermissions.read()).thenAnswer((_) async => denied);
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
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
        verify(() => mockPermissions.read()).called(1);
        verify(() => mockPerformScan(any())).called(1);
      },
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'when neither the prompt nor the read answers, it fails with Retry '
      'instead of hanging, and invents no permission state',
      build: () {
        when(() => mockPermissions.request()).thenThrow(requestAlreadyRunning);
        when(() => mockPermissions.read())
            .thenThrow(PlatformException(code: 'unavailable'));
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanPermissionRequested()),
      expect: () => [
        const WifiScanInProgress(),
        const WifiScanFailure(AppStrings.scanPermissionUnreadable),
      ],
      verify: (_) => verifyNever(() => mockPerformScan(any())),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'a permission read that timed out ends the scan with the unreadable '
      'message, and the next scan runs',
      build: () {
        var call = 0;
        when(() => mockPermissions.read()).thenAnswer((_) async {
          if (call++ == 0) {
            throw TimeoutException('The permission state did not answer');
          }
          return const ScanPermission.granted();
        });
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanTwice,
      expect: () => [
        const WifiScanInProgress(),
        const WifiScanFailure(AppStrings.scanPermissionUnreadable),
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
      verify: (_) => verify(() => mockPerformScan(any())).called(1),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'a prompt that timed out on its first status read still falls back to '
      'a read, and fails only when that stalls as well',
      build: () {
        when(() => mockPermissions.request())
            .thenThrow(TimeoutException('The service status did not answer'));
        when(() => mockPermissions.read())
            .thenThrow(TimeoutException('The permission state did not answer'));
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanPermissionRequested()),
      expect: () => [
        const WifiScanInProgress(),
        const WifiScanFailure(AppStrings.scanPermissionUnreadable),
      ],
      verify: (_) => verifyNever(() => mockPerformScan(any())),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'an unreadable permission state on a plain start fails instead of '
      'hanging, and the next start runs normally',
      build: () {
        var call = 0;
        when(() => mockPermissions.read()).thenAnswer((_) async {
          if (call++ == 0) throw PlatformException(code: 'unavailable');
          return const ScanPermission.granted();
        });
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanTwice,
      expect: () => [
        const WifiScanInProgress(),
        const WifiScanFailure(AppStrings.scanPermissionUnreadable),
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'WifiScanPermissionRequested fires the real prompt; WifiScanStarted '
      'only reads the current state',
      build: () {
        stubScans([fakeScanResult]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      verify: (_) {
        verify(() => mockPermissions.read()).called(1);
        verifyNever(() => mockPermissions.request());
      },
    );
  });

  group('app resumed', () {
    /// A scan, then a return to the front.
    Future<void> scanThenResume(WifiScanBloc bloc) async {
      bloc.add(const WifiScanStarted());
      await Future<void>.delayed(Duration.zero);
      bloc.add(const WifiScanAppResumed());
    }

    /// Stamped when the test runs, because the age is measured against the
    /// real clock.
    ScanResult scanResultAged(Duration age) =>
        scanResultAt(DateTime.now().subtract(age));

    blocTest<WifiScanBloc, WifiScanState>(
      'leaves the first scan to the dashboard',
      build: buildBloc,
      act: (bloc) => bloc.add(const WifiScanAppResumed()),
      expect: () => <WifiScanState>[],
      verify: (_) => verifyNever(() => mockPerformScan(any())),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'keeps a result only just measured',
      build: () {
        stubScans([scanResultAged(const Duration(seconds: 20))]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanThenResume,
      expect: () => [isA<WifiScanInProgress>(), isA<WifiScanSuccess>()],
      verify: (_) => verify(() => mockPerformScan(any())).called(1),
    );

    for (final (name, age) in <(String, Duration)>[
      ('measures again when the result is 31 seconds old',
        Duration(seconds: 31)),
      ('measures again when the clock moved back, so the age is unknown',
        Duration(minutes: -5)),
    ]) {
      blocTest<WifiScanBloc, WifiScanState>(
        name,
        build: () {
          stubScans([scanResultAged(age), scanResultAged(Duration.zero)]);
          stubSaveSucceeds();
          return buildBloc();
        },
        act: scanThenResume,
        expect: () => [
          isA<WifiScanInProgress>(),
          isA<WifiScanSuccess>(),
          isA<WifiScanInProgress>(),
          isA<WifiScanSuccess>(),
        ],
        verify: (_) {
          verify(() => mockPerformScan(any())).called(2);
          verifyNever(() => mockPermissions.request());
        },
      );
    }

    blocTest<WifiScanBloc, WifiScanState>(
      'retries a failed scan, such as one made before Wi-Fi was turned on',
      build: () {
        var call = 0;
        when(() => mockPerformScan(any())).thenAnswer((_) async => call++ == 0
            ? const Left(ScanFailure('no wifi'))
            : Right(fakeScanResult));
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanThenResume,
      expect: () => [
        const WifiScanInProgress(),
        const WifiScanFailure('no wifi'),
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'measures a fresh result again when a permission was granted in the '
      'settings meanwhile',
      build: () {
        var read = 0;
        when(() => mockPermissions.read()).thenAnswer(
            (_) async => read++ == 0 ? denied : const ScanPermission.granted());
        final fresh = scanResultAged(Duration.zero);
        stubScans([fresh, fresh]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanThenResume,
      expect: () => [
        isA<WifiScanInProgress>(),
        isA<WifiScanSuccess>()
            .having((s) => s.permission, 'permission', denied),
        isA<WifiScanInProgress>(),
        isA<WifiScanSuccess>().having((s) => s.permission, 'permission',
            const ScanPermission.granted()),
      ],
      verify: (_) => verifyNever(() => mockPermissions.request()),
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'keeps a fresh result when the permission state cannot be read',
      build: () {
        var read = 0;
        when(() => mockPermissions.read()).thenAnswer((_) async {
          if (read++ > 0) throw PlatformException(code: 'unavailable');
          return const ScanPermission.granted();
        });
        stubScans([scanResultAged(Duration.zero)]);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanThenResume,
      expect: () => [isA<WifiScanInProgress>(), isA<WifiScanSuccess>()],
    );

    late Completer<Either<Failure, ScanResult>> pendingScan;
    blocTest<WifiScanBloc, WifiScanState>(
      'is ignored while a scan is running, as when its permission dialog '
      'closes',
      build: () {
        pendingScan = Completer<Either<Failure, ScanResult>>();
        when(() => mockPerformScan(any())).thenAnswer((_) => pendingScan.future);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) async {
        bloc.add(const WifiScanPermissionRequested());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const WifiScanAppResumed());
        await Future<void>.delayed(Duration.zero);
        pendingScan.complete(Right(fakeScanResult));
      },
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
      verify: (_) => verify(() => mockPerformScan(any())).called(1),
    );

    group('history', () {
      /// [fakeScanResult] is years old, so every resume measures again.
      final later = t0.add(const Duration(days: 1));

      for (final (name, first, second, expectedSaves)
          in <(String, ScanResult, ScanResult, int)>[
        (
          'an automatic rescan that finds the same thing is not a new entry, '
              'however much later it runs',
          fakeScanResult,
          scanResultAt(later),
          1,
        ),
        (
          'nor on a network the OS would not name',
          scanResultAt(t0, ssid: null, bssid: null),
          scanResultAt(later, ssid: null, bssid: null),
          1,
        ),
        (
          'an automatic rescan on another network is a new entry',
          fakeScanResult,
          scanResultAt(later, ssid: 'OtherNet'),
          2,
        ),
        (
          'an automatic rescan with another verdict is a new entry',
          fakeScanResult,
          scanResultAt(later, verdict: VerdictLevel.notSecure),
          2,
        ),
        (
          'an automatic rescan with another score is a new entry',
          fakeScanResult,
          scanResultAt(later, score: 85),
          2,
        ),
      ]) {
        blocTest<WifiScanBloc, WifiScanState>(
          name,
          build: () {
            stubScans([first, second]);
            stubSaveSucceeds();
            return buildBloc();
          },
          act: scanThenResume,
          verify: (_) {
            verify(() => mockPerformScan(any())).called(2);
            verify(() => mockSaveResult(any())).called(expectedSaves);
          },
        );
      }

      blocTest<WifiScanBloc, WifiScanState>(
        'a manual scan after a skipped automatic one is still recorded',
        build: () {
          stubScans([
            fakeScanResult,
            scanResultAt(t0.add(const Duration(hours: 1))),
            scanResultAt(t0.add(const Duration(hours: 1, seconds: 10))),
          ]);
          stubSaveSucceeds();
          return buildBloc();
        },
        act: (bloc) async {
          await scanThenResume(bloc);
          await Future<void>.delayed(Duration.zero);
          bloc.add(const WifiScanStarted());
        },
        verify: (_) => verify(() => mockSaveResult(any())).called(2),
      );
    });
  });

  group('one scan at a time', () {
    late Completer<Either<Failure, ScanResult>> pendingScan;

    blocTest<WifiScanBloc, WifiScanState>(
      'drops a start or a permission request that arrives while a scan is '
      'running',
      build: () {
        pendingScan = Completer<Either<Failure, ScanResult>>();
        when(() => mockPerformScan(any())).thenAnswer((_) => pendingScan.future);
        stubSaveSucceeds();
        return buildBloc();
      },
      act: (bloc) async {
        bloc.add(const WifiScanStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const WifiScanStarted());
        bloc.add(const WifiScanPermissionRequested());
        await Future<void>.delayed(Duration.zero);
        pendingScan.complete(Right(fakeScanResult));
      },
      expect: () => [
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
      verify: (_) {
        verify(() => mockPerformScan(any())).called(1);
        verifyNever(() => mockPermissions.request());
      },
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'an unexpected throw ends in a failure with Retry, not a spinner, and '
      'the next start runs',
      build: () {
        var call = 0;
        when(() => mockPerformScan(any())).thenAnswer((_) async {
          if (call++ == 0) throw StateError('platform channel went away');
          return Right(fakeScanResult);
        });
        stubSaveSucceeds();
        return buildBloc();
      },
      act: scanTwice,
      expect: () => [
        const WifiScanInProgress(),
        const WifiScanFailure(AppStrings.scanInterrupted),
        const WifiScanInProgress(),
        WifiScanSuccess(fakeScanResult, historySaved: true),
      ],
      errors: () => [isA<StateError>()],
    );

    blocTest<WifiScanBloc, WifiScanState>(
      'an unexpected throw keeps the permission state already read, so the '
      'failure screen can still prompt',
      build: () {
        when(() => mockPermissions.read()).thenAnswer((_) async => denied);
        when(() => mockPerformScan(any()))
            .thenThrow(StateError('platform channel went away'));
        return buildBloc();
      },
      act: (bloc) => bloc.add(const WifiScanStarted()),
      expect: () => [
        const WifiScanInProgress(),
        const WifiScanFailure(AppStrings.scanInterrupted, denied),
      ],
      errors: () => [isA<StateError>()],
    );
  });
}
