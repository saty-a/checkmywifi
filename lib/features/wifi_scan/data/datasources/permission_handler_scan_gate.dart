import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:injectable/injectable.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../domain/entities/scan_permission.dart';
import '../../domain/repositories/scan_permission_gate.dart';

/// [ScanPermissionGate] over `permission_handler`.
///
/// Location is the only permission it asks for, on both platforms.
/// `wifi_scan` gates only on location plus "location services enabled", and
/// from Android 10 on, scan results and the connected network's SSID/BSSID
/// need fine location whatever else is granted. NEARBY_WIFI_DEVICES is not
/// consulted:
/// it covers Wi-Fi Aware, Wi-Fi Direct, RTT and local-only hotspots, not the
/// reads SpotSafe makes, and below Android 13 `permission_handler` has no
/// manifest name for it, so it reports it refused without ever showing a
/// dialog. Requiring it made every phone on Android 12 or older look
/// permanently unable to scan.
///
/// Every status read has a budget of its own, so a platform channel that never
/// answers ends the scan with "permission state unreadable" instead of leaving
/// it running. The prompt has none: it waits for the user.
@LazySingleton(as: ScanPermissionGate)
class PermissionHandlerScanGate implements ScanPermissionGate {
  const PermissionHandlerScanGate() : readBudget = kPermissionReadBudget;

  /// For tests, which cannot wait the real budget out.
  @visibleForTesting
  const PermissionHandlerScanGate.withBudget(this.readBudget);

  /// How long one status read may take. A read answers in milliseconds.
  static const Duration kPermissionReadBudget = Duration(seconds: 3);

  final Duration readBudget;

  /// Throws [TimeoutException] when [read] has not answered within the budget.
  Future<T> _within<T>(Future<T> read) => read.timeout(
        readBudget,
        onTimeout: () => throw TimeoutException(
          'The permission state did not answer within '
          '${readBudget.inMilliseconds} ms.',
          readBudget,
        ),
      );

  /// While-in-use is all the scan needs; SpotSafe never reads location in the
  /// background.
  static const PermissionWithService _location = Permission.locationWhenInUse;

  static const ScanPermission _serviceOff = ScanPermission(
    granted: false,
    problem: ScanPermissionProblem.serviceOff,
  );

  @override
  Future<ScanPermission> read() async {
    if (!await _within(_location.serviceStatus.isEnabled)) return _serviceOff;
    return _fromStatus(await _within(_location.status));
  }

  @override
  Future<ScanPermission> request() async {
    // The service is a device-wide switch: prompting for a permission cannot
    // turn it on, so saying so beats a dialog that changes nothing.
    if (!await _within(_location.serviceStatus.isEnabled)) return _serviceOff;

    try {
      // Not budgeted: the dialog stays up for as long as the user takes.
      await _location.request();
    } on PlatformException {
      // "A request for permissions is already running", or no activity to
      // show the dialog on. Either way the dialog's answer is not ours to
      // report, but the current status still is, and it is read below.
    }

    // The status is read again rather than trusting what request() returned.
    // On Android, permission_handler answers a location request with the
    // COARSE result, so a user who picks "Approximate" gets "granted" back.
    // The status check requires FINE as well, and FINE is what scan results
    // and the network's name need from Android 10 on. On iPhone the status
    // is the same answer the prompt gave.
    return _fromStatus(await _within(_location.status));
  }

  static ScanPermission _fromStatus(PermissionStatus status) {
    if (_isUsable(status)) return const ScanPermission.granted();
    return ScanPermission(
      granted: false,
      problem: status.isPermanentlyDenied || status.isRestricted
          ? ScanPermissionProblem.permanentlyDenied
          : ScanPermissionProblem.denied,
      missing: const <ScanPermissionKind>[ScanPermissionKind.location],
    );
  }

  static bool _isUsable(PermissionStatus status) =>
      status.isGranted || status.isLimited || status.isProvisional;
}
