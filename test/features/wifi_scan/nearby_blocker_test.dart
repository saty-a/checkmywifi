import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_permission.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/pages/nearby_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_scan/wifi_scan.dart';

void main() {
  group('fromCanStartScan', () {
    const cases = <(CanStartScan, NearbyBlocker?)>[
      (CanStartScan.yes, null),
      (CanStartScan.notSupported, NearbyBlocker.notSupported),
      (
        CanStartScan.noLocationPermissionRequired,
        NearbyBlocker.permissionRequired
      ),
      (
        CanStartScan.noLocationPermissionDenied,
        NearbyBlocker.permissionBlocked
      ),
      (
        CanStartScan.noLocationPermissionUpgradeAccuracy,
        NearbyBlocker.preciseRequired
      ),
      (CanStartScan.noLocationServiceDisabled, NearbyBlocker.serviceOff),
      (CanStartScan.failed, NearbyBlocker.scanFailed),
    ];

    test('covers every value', () {
      expect(cases.map((c) => c.$1).toSet(), CanStartScan.values.toSet());
    });

    for (final (can, expected) in cases) {
      test('$can -> $expected', () {
        expect(NearbyBlocker.fromCanStartScan(can), expected);
      });
    }
  });

  group('fromCanGetScannedResults', () {
    const cases = <(CanGetScannedResults, NearbyBlocker?)>[
      (CanGetScannedResults.yes, null),
      (CanGetScannedResults.notSupported, NearbyBlocker.notSupported),
      (
        CanGetScannedResults.noLocationPermissionRequired,
        NearbyBlocker.permissionRequired
      ),
      (
        CanGetScannedResults.noLocationPermissionDenied,
        NearbyBlocker.permissionBlocked
      ),
      (
        CanGetScannedResults.noLocationPermissionUpgradeAccuracy,
        NearbyBlocker.preciseRequired
      ),
      (
        CanGetScannedResults.noLocationServiceDisabled,
        NearbyBlocker.serviceOff
      ),
    ];

    test('covers every value', () {
      expect(
        cases.map((c) => c.$1).toSet(),
        CanGetScannedResults.values.toSet(),
      );
    });

    for (final (can, expected) in cases) {
      test('$can -> $expected', () {
        expect(NearbyBlocker.fromCanGetScannedResults(can), expected);
      });
    }
  });

  group('fromPermission', () {
    const cases = <(ScanPermission, NearbyBlocker?)>[
      (ScanPermission.granted(), null),
      (
        ScanPermission(
          granted: false,
          problem: ScanPermissionProblem.denied,
          missing: [ScanPermissionKind.location],
        ),
        NearbyBlocker.permissionRequired
      ),
      (
        ScanPermission(
          granted: false,
          problem: ScanPermissionProblem.permanentlyDenied,
          missing: [ScanPermissionKind.location],
        ),
        NearbyBlocker.permissionBlocked
      ),
      (
        ScanPermission(
          granted: false,
          problem: ScanPermissionProblem.serviceOff,
        ),
        NearbyBlocker.serviceOff
      ),
    ];

    for (final (permission, expected) in cases) {
      test('$permission -> $expected', () {
        expect(NearbyBlocker.fromPermission(permission), expected);
      });
    }
  });

  // One shared "needs location services" line used to cover every reason.
  test('every blocker has its own message', () {
    final messages = NearbyBlocker.values.map((b) => b.message).toList();
    expect(messages.toSet(), hasLength(messages.length));
  });
}
