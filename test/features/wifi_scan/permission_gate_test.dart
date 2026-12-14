import 'dart:async';

import 'package:checkmywifi/features/wifi_scan/data/datasources/permission_handler_scan_gate.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_permission.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// permission_handler re-exports Permission and PermissionStatus but not the
// platform class a test has to replace, so the interface package it depends
// on is imported directly here.
// ignore: depend_on_referenced_packages
import 'package:permission_handler_platform_interface/permission_handler_platform_interface.dart';

/// Stands in for the native side of permission_handler and records every
/// question the gate asks it.
class FakePermissionHandlerPlatform extends PermissionHandlerPlatform {
  FakePermissionHandlerPlatform({
    this.service = ServiceStatus.enabled,
    this.status = PermissionStatus.denied,
    this.requestAnswer,
    this.statusAfterRequest,
    this.requestThrows = false,
    this.statusNeverAnswers = false,
    this.serviceNeverAnswers = false,
    this.statusNeverAnswersAfterRequest = false,
  });

  /// Simulates a platform channel that never replies to a status check.
  final bool statusNeverAnswers;

  /// Simulates a platform channel that never replies to a service check.
  final bool serviceNeverAnswers;

  /// The status read answers before the prompt but not after it closes.
  final bool statusNeverAnswersAfterRequest;

  ServiceStatus service;

  /// What a status check reports.
  PermissionStatus status;

  /// What request() itself answers. Null means it echoes the status.
  final PermissionStatus? requestAnswer;

  /// What a status check reports once the prompt has closed. Null leaves the
  /// status unchanged.
  final PermissionStatus? statusAfterRequest;

  /// Simulates "A request for permissions is already running".
  final bool requestThrows;

  final List<Permission> statusChecks = [];
  final List<Permission> serviceChecks = [];
  final List<List<Permission>> requests = [];

  /// Every permission the gate asked about, whichever way it asked.
  Set<Permission> get consulted => {
        ...statusChecks,
        ...serviceChecks,
        for (final r in requests) ...r,
      };

  @override
  Future<PermissionStatus> checkPermissionStatus(Permission permission) async {
    statusChecks.add(permission);
    if (statusNeverAnswers ||
        (statusNeverAnswersAfterRequest && requests.isNotEmpty)) {
      return Completer<PermissionStatus>().future;
    }
    return status;
  }

  @override
  Future<ServiceStatus> checkServiceStatus(Permission permission) async {
    serviceChecks.add(permission);
    if (serviceNeverAnswers) return Completer<ServiceStatus>().future;
    return service;
  }

  @override
  Future<Map<Permission, PermissionStatus>> requestPermissions(
      List<Permission> permissions) async {
    requests.add(List.of(permissions));
    if (requestThrows) {
      throw PlatformException(
        code: 'PermissionHandler.PermissionManager',
        message: 'A request for permissions is already running, please wait '
            'for it to finish before doing another request.',
      );
    }
    final answer = requestAnswer ?? statusAfterRequest ?? status;
    if (statusAfterRequest != null) status = statusAfterRequest!;
    return {for (final p in permissions) p: answer};
  }
}

const _granted = ScanPermission.granted();
const _denied = ScanPermission(
  granted: false,
  problem: ScanPermissionProblem.denied,
  missing: [ScanPermissionKind.location],
);
const _blocked = ScanPermission(
  granted: false,
  problem: ScanPermissionProblem.permanentlyDenied,
  missing: [ScanPermissionKind.location],
);
const _serviceOff = ScanPermission(
  granted: false,
  problem: ScanPermissionProblem.serviceOff,
);

void main() {
  late PermissionHandlerPlatform original;
  late FakePermissionHandlerPlatform fake;
  const gate = PermissionHandlerScanGate();

  setUpAll(() => original = PermissionHandlerPlatform.instance);
  tearDownAll(() => PermissionHandlerPlatform.instance = original);

  void install(FakePermissionHandlerPlatform platform) {
    fake = platform;
    PermissionHandlerPlatform.instance = platform;
  }

  group('read()', () {
    const cases = <(PermissionStatus, ScanPermission)>[
      (PermissionStatus.granted, _granted),
      (PermissionStatus.limited, _granted),
      (PermissionStatus.provisional, _granted),
      (PermissionStatus.denied, _denied),
      (PermissionStatus.permanentlyDenied, _blocked),
      // Parental controls or device management: the user cannot change it
      // from the prompt either, only from settings (if at all).
      (PermissionStatus.restricted, _blocked),
    ];

    for (final (status, expected) in cases) {
      test('maps $status to $expected', () async {
        install(FakePermissionHandlerPlatform(status: status));

        expect(await gate.read(), expected);
        expect(fake.requests, isEmpty, reason: 'read() must never prompt');
      });
    }

    test('reports the location service off before looking at the permission',
        () async {
      install(FakePermissionHandlerPlatform(
        service: ServiceStatus.disabled,
        status: PermissionStatus.granted,
      ));

      expect(await gate.read(), _serviceOff);
      expect(fake.statusChecks, isEmpty);
    });
  });

  group('a status read that never answers', () {
    // A real budget is seconds; these only need to be shorter than the test.
    const impatient =
        PermissionHandlerScanGate.withBudget(Duration(milliseconds: 50));

    test('read() gives up on the permission status instead of waiting',
        () async {
      install(FakePermissionHandlerPlatform(statusNeverAnswers: true));

      await expectLater(impatient.read(), throwsA(isA<TimeoutException>()));
    });

    test('read() gives up on the service status too', () async {
      install(FakePermissionHandlerPlatform(serviceNeverAnswers: true));

      await expectLater(impatient.read(), throwsA(isA<TimeoutException>()));
      expect(fake.statusChecks, isEmpty);
    });

    test('request() gives up on the service status before the prompt, and '
        'does not prompt', () async {
      install(FakePermissionHandlerPlatform(serviceNeverAnswers: true));

      await expectLater(
          impatient.request(), throwsA(isA<TimeoutException>()));
      expect(fake.requests, isEmpty);
    });

    test('request() gives up on the status read after the prompt closed',
        () async {
      install(FakePermissionHandlerPlatform(
        statusNeverAnswersAfterRequest: true,
      ));

      await expectLater(
          impatient.request(), throwsA(isA<TimeoutException>()));
      expect(fake.requests, hasLength(1));
    });

    test('a read that answers in time is not cut short', () async {
      install(FakePermissionHandlerPlatform(status: PermissionStatus.granted));

      expect(await impatient.read(), _granted);
    });

    test('the prompt itself is not on the budget', () async {
      // The user may take far longer than the budget to answer the dialog.
      install(_SlowPromptPlatform(
        const Duration(milliseconds: 200),
        PermissionStatus.granted,
      ));

      expect(await impatient.request(), _granted);
    });
  });

  group('iPhone with Precise Location off', () {
    PermissionHandlerScanGate iphone(Future<bool?> Function() precise) =>
        PermissionHandlerScanGate.withBudget(
          const Duration(milliseconds: 50),
          ios: true,
          readPrecise: precise,
        );

    const approximate = ScanPermission(
      granted: false,
      problem: ScanPermissionProblem.approximate,
      missing: [ScanPermissionKind.location],
    );

    test('read() reports the missing precision, though the status is granted',
        () async {
      install(FakePermissionHandlerPlatform(status: PermissionStatus.granted));

      expect(await iphone(() async => false).read(), approximate);
    });

    test('request() reports it after the prompt closed', () async {
      install(FakePermissionHandlerPlatform(status: PermissionStatus.granted));

      expect(await iphone(() async => false).request(), approximate);
    });

    test('Precise Location on is a plain grant', () async {
      install(FakePermissionHandlerPlatform(status: PermissionStatus.granted));

      expect(await iphone(() async => true).read(), _granted);
    });

    test('a setting that cannot be read leaves the grant alone', () async {
      install(FakePermissionHandlerPlatform(status: PermissionStatus.granted));

      expect(await iphone(() async => null).read(), _granted);
      expect(await iphone(() async => throw StateError('no channel')).read(),
          _granted);
      expect(await iphone(() => Completer<bool?>().future).read(), _granted);
    });

    test('a refusal is reported as it was, with no precision read', () async {
      install(FakePermissionHandlerPlatform(status: PermissionStatus.denied));
      var asked = 0;

      final result = await iphone(() async {
        asked++;
        return false;
      }).read();

      expect(result, _denied);
      expect(asked, 0);
    });

    test('other platforms never read it: Android already needs fine location',
        () async {
      install(FakePermissionHandlerPlatform(status: PermissionStatus.granted));
      var asked = 0;
      final android = PermissionHandlerScanGate.withBudget(
        const Duration(milliseconds: 50),
        ios: false,
        readPrecise: () async {
          asked++;
          return false;
        },
      );

      expect(await android.read(), _granted);
      expect(asked, 0);
    });
  });

  group('request()', () {
    test('a grant is read back as granted', () async {
      install(FakePermissionHandlerPlatform(
        statusAfterRequest: PermissionStatus.granted,
      ));

      expect(await gate.request(), _granted);
      expect(fake.requests, [
        [Permission.locationWhenInUse],
      ]);
    });

    test('a refusal is read back as denied', () async {
      install(FakePermissionHandlerPlatform(
        statusAfterRequest: PermissionStatus.denied,
      ));

      expect(await gate.request(), _denied);
    });

    test('a second refusal is read back as permanently denied', () async {
      install(FakePermissionHandlerPlatform(
        statusAfterRequest: PermissionStatus.permanentlyDenied,
      ));

      expect(await gate.request(), _blocked);
    });

    test('with the location service off it does not prompt at all', () async {
      install(FakePermissionHandlerPlatform(service: ServiceStatus.disabled));

      expect(await gate.request(), _serviceOff);
      expect(fake.requests, isEmpty);
    });

    // permission_handler on Android answers a location request with the
    // COARSE result, so "Approximate" comes back as granted while the status
    // check, which also needs FINE, still says denied.
    test('reports the status read back, not the answer the prompt gave',
        () async {
      install(FakePermissionHandlerPlatform(
        requestAnswer: PermissionStatus.granted,
        statusAfterRequest: PermissionStatus.denied,
      ));

      expect(await gate.request(), _denied);
      expect(fake.statusChecks, [Permission.locationWhenInUse],
          reason: 'the status must be read once the prompt has closed');
    });

    test('falls back to the current status when the prompt cannot run',
        () async {
      install(FakePermissionHandlerPlatform(
        status: PermissionStatus.granted,
        requestThrows: true,
      ));
      expect(await gate.request(), _granted);

      install(FakePermissionHandlerPlatform(requestThrows: true));
      expect(await gate.request(), _denied);
    });
  });

  // Nearby Wi-Fi devices has no manifest name below Android 13, where
  // permission_handler reports it refused without showing a dialog. Asking
  // about it made every Android 12-and-older phone look unable to scan.
  test('never consults the nearby Wi-Fi devices permission', () async {
    for (final status in PermissionStatus.values) {
      install(FakePermissionHandlerPlatform(
        status: status,
        statusAfterRequest: status,
      ));
      await gate.read();
      await gate.request();

      expect(fake.consulted, {Permission.locationWhenInUse},
          reason: 'status $status');
    }
  });
}

/// A platform whose prompt stays up for [delay] before the user answers.
class _SlowPromptPlatform extends FakePermissionHandlerPlatform {
  _SlowPromptPlatform(this.delay, PermissionStatus answer)
      : super(status: PermissionStatus.denied, statusAfterRequest: answer);

  final Duration delay;

  @override
  Future<Map<Permission, PermissionStatus>> requestPermissions(
      List<Permission> permissions) async {
    await Future<void>.delayed(delay);
    return super.requestPermissions(permissions);
  }
}
