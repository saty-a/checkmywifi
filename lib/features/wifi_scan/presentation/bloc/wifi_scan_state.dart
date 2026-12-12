part of 'wifi_scan_bloc.dart';

sealed class WifiScanState extends Equatable {
  const WifiScanState();
}

final class WifiScanInitial extends WifiScanState {
  const WifiScanInitial();
  @override
  List<Object?> get props => [];
}

final class WifiScanInProgress extends WifiScanState {
  const WifiScanInProgress();
  @override
  List<Object?> get props => [];
}

final class WifiScanSuccess extends WifiScanState {
  const WifiScanSuccess(
    this.result, {
    this.permission = const ScanPermission.granted(),
    this.historySaved = false,
    this.historyWarning,
  });

  final ScanResult result;

  /// What the OS said about the scan permissions when this measurement was
  /// taken. When it is not granted the result is real but narrower, and every
  /// screen showing it offers the prompt rather than hiding the shortfall.
  final ScanPermission permission;

  /// True when this scan added a new entry to history. A listener on this bloc
  /// dispatches `HistoryLoadRequested` when it is true, so the History tab is
  /// current whether or not it happens to be mounted. False also covers the
  /// deliberate skip: a scan that finds the same network, verdict and score
  /// as the last entry is the same observation, not a new one, when it runs
  /// inside two minutes or when the app started it by itself.
  final bool historySaved;

  /// Non-fatal: the scan succeeded but the entry could not be stored. The
  /// score on screen is real; the History tab simply will not show it.
  final String? historyWarning;

  @override
  List<Object?> get props =>
      [result, permission, historySaved, historyWarning];
}

final class WifiScanFailure extends WifiScanState {
  const WifiScanFailure(
    this.message, [
    this.permission = const ScanPermission.granted(),
  ]);

  final String message;

  /// Carried through so a failure screen can still offer the permission
  /// prompt when that is what is actually missing.
  final ScanPermission permission;

  @override
  List<Object?> get props => [message, permission];
}
