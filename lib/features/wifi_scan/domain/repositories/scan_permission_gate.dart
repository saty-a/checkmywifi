import '../entities/scan_permission.dart';

/// The one place that talks to the permission system.
///
/// It exists so the permission flow is not trapped inside one page: the Reports
/// tab used to offer a "Run New Scan" button on its permission screen that
/// could never prompt, because only the dashboard owned the request. Both
/// screens now dispatch the same event, which reaches this gate.
abstract interface class ScanPermissionGate {
  /// Reads the current state without prompting.
  Future<ScanPermission> read();

  /// Fires the real system prompt, then reports the status as it stands once
  /// the prompt has closed. The status is read back rather than taken from
  /// the prompt's own answer, because on Android that answer can say
  /// "granted" for approximate location, which the radio read cannot use.
  /// When the location *service* is off it reports that instead, because no
  /// permission grant can substitute for a device-wide switch.
  Future<ScanPermission> request();
}
