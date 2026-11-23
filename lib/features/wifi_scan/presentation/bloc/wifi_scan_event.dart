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
