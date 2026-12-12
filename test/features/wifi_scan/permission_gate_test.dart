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
  });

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
    return status;
  }

  @override
  Future<ServiceStatus> checkServiceStatus(Permission permission) async {
    serviceChecks.add(permission);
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
