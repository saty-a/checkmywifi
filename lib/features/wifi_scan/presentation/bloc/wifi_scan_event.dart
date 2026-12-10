part of 'wifi_scan_bloc.dart';

sealed class WifiScanEvent extends Equatable {
  const WifiScanEvent();
}

/// Measure the network with whatever permissions are already granted.
final class WifiScanStarted extends WifiScanEvent {
  const WifiScanStarted();
  @override
  List<Object?> get props => [];
}

/// Ask the system for the permissions the radio read needs, then measure.
///
/// Any screen can dispatch it, which is the point: the permission prompt used
/// to exist only inside the dashboard's State, so the Reports tab could offer
/// nothing but a rescan that hit the same wall again.
final class WifiScanPermissionRequested extends WifiScanEvent {
  const WifiScanPermissionRequested();
  @override
  List<Object?> get props => [];
}

/// The app came back to the front.
///
/// The bloc rescans only when the result on screen may no longer describe
/// the current network, and it never prompts for permission.
final class WifiScanAppResumed extends WifiScanEvent {
  const WifiScanAppResumed();
  @override
  List<Object?> get props => [];
}

/// The stored history was erased, so the entry this bloc last wrote is gone.
///
/// Dispatched by the History page once the erase has succeeded. Without it the
/// duplicate filter still remembered the deleted entry, and a rescan of the
/// same network inside two minutes was skipped as a repeat, leaving History
/// empty right after the user had scanned.
final class WifiScanHistoryCleared extends WifiScanEvent {
  const WifiScanHistoryCleared();
  @override
  List<Object?> get props => [];
}
