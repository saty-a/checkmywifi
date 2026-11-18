import 'dart:io';

import 'package:injectable/injectable.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../domain/entities/scan_permission.dart';
import '../../domain/repositories/scan_permission_gate.dart';

/// [ScanPermissionGate] over `permission_handler`.
///
/// `wifi_scan` gates only on ACCESS_FINE/COARSE_LOCATION plus "location
/// services enabled" and never checks NEARBY_WIFI_DEVICES, so location is what
/// actually decides whether the radio read works. Nearby-Wi-Fi-devices is
/// requested alongside it on Android 13+ because the manifest declares it and
/// the user should be asked once, not twice.
@LazySingleton(as: ScanPermissionGate)
class PermissionHandlerScanGate implements ScanPermissionGate {
  const PermissionHandlerScanGate();

  /// iOS has no nearby-devices permission at all, so the list is location-only
  /// there rather than a request that silently resolves to "granted".
  List<ScanPermissionKind> get _required => <ScanPermissionKind>[
        ScanPermissionKind.location,
        if (Platform.isAndroid) ScanPermissionKind.nearbyWifiDevices,
      ];

  @override
  Future<ScanPermission> read() async {
    if (!await Permission.locationWhenInUse.serviceStatus.isEnabled) {
      return const ScanPermission(
        granted: false,
        problem: ScanPermissionProblem.serviceOff,
      );
    }

    final missing = <ScanPermissionKind>[];
    var permanent = false;
    for (final kind in _required) {
      final status = await _permissionOf(kind).status;
      if (_isUsable(status)) continue;
      missing.add(kind);
      if (status.isPermanentlyDenied || status.isRestricted) permanent = true;
    }

    return _statusFrom(missing, permanent);
  }

  @override
  Future<ScanPermission> request() async {
    // The service is a device-wide switch: prompting for a permission cannot
    // turn it on, so saying so beats a dialog that changes nothing.
    if (!await Permission.locationWhenInUse.serviceStatus.isEnabled) {
      return const ScanPermission(
        granted: false,
        problem: ScanPermissionProblem.serviceOff,
      );
    }

    final kinds = _required;
    final results =
        await kinds.map(_permissionOf).toList(growable: false).request();

    final missing = <ScanPermissionKind>[];
    var permanent = false;
    for (final kind in kinds) {
      final status = results[_permissionOf(kind)] ?? PermissionStatus.denied;
      if (_isUsable(status)) continue;
      missing.add(kind);
      if (status.isPermanentlyDenied || status.isRestricted) permanent = true;
    }

    return _statusFrom(missing, permanent);
  }

  static ScanPermission _statusFrom(
      List<ScanPermissionKind> missing, bool permanent) {
    if (missing.isEmpty) return const ScanPermission.granted();
    return ScanPermission(
      granted: false,
      problem: permanent
          ? ScanPermissionProblem.permanentlyDenied
          : ScanPermissionProblem.denied,
      missing: List.unmodifiable(missing),
    );
  }

  static bool _isUsable(PermissionStatus status) =>
      status.isGranted || status.isLimited || status.isProvisional;

  static Permission _permissionOf(ScanPermissionKind kind) => switch (kind) {
        ScanPermissionKind.location => Permission.locationWhenInUse,
        ScanPermissionKind.nearbyWifiDevices => Permission.nearbyWifiDevices,
      };
}
