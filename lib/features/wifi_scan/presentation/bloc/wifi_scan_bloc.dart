import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

import '../../domain/entities/scan_permission.dart';
import '../../domain/entities/scan_result.dart';
import '../../domain/repositories/scan_permission_gate.dart';
import '../../domain/usecases/perform_wifi_scan_usecase.dart';
import '../../../history/domain/entities/scan_history_entry.dart';
import '../../../history/domain/usecases/save_scan_result_usecase.dart';
import '../../../../core/usecases/usecase.dart';

part 'wifi_scan_event.dart';
part 'wifi_scan_state.dart';

/// Two consecutive scans of the same access point inside this window are the
/// same observation, so only the first is written to history. Without it,
/// history counts navigation instead of scanning.
const _kDuplicateScanWindow = Duration(minutes: 2);

/// The single source of scan state for the whole shell.
///
/// Registered as a lazy singleton and provided with
/// `BlocProvider.value(value: sl<WifiScanBloc>())`, so the Reports tab reads
/// the result of the scan the Dashboard ran instead of being handed it through
/// a route `extra` that tab navigation never carries.
///
/// The permission flow lives here rather than inside one page, so every screen
/// can offer a button that really prompts. A refusal does not stop the scan:
/// the five network probes still run and the two radio-derived checks report
/// themselves unavailable, which is what the onboarding copy promises.
@lazySingleton
class WifiScanBloc extends Bloc<WifiScanEvent, WifiScanState> {
  WifiScanBloc(
    this._performScan,
    this._saveScanResult,
    this._permissions,
  ) : super(const WifiScanInitial()) {
    on<WifiScanStarted>(_onScanStarted);
    on<WifiScanPermissionRequested>(_onPermissionRequested);
  }

  final PerformWifiScanUseCase _performScan;
  final SaveScanResultUseCase _saveScanResult;
  final ScanPermissionGate _permissions;

  /// Identity of the last network written to history, and when.
  String? _lastPersistedKey;
  DateTime? _lastPersistedAt;

  /// Reads the permission state without prompting, then scans with whatever
  /// it found. A denial narrows the scan; it never cancels it.
  Future<void> _onScanStarted(
      WifiScanStarted event, Emitter<WifiScanState> emit) async {
    emit(const WifiScanInProgress());
    await _scan(emit, await _permissions.read());
  }

  /// Fires the real system prompt, then scans. Bound to the "Grant permission"
  /// control on every screen that can show one, so a user on the Reports tab
  /// is no longer stuck with a button that re-runs a scan which cannot help.
  Future<void> _onPermissionRequested(
      WifiScanPermissionRequested event, Emitter<WifiScanState> emit) async {
    emit(const WifiScanInProgress());
    await _scan(emit, await _permissions.request());
  }

  Future<void> _scan(
      Emitter<WifiScanState> emit, ScanPermission permission) async {
    final result = await _performScan(const NoParams());

    await result.fold(
      (failure) async => emit(WifiScanFailure(failure.message, permission)),
      (scanResult) async {
        // The save is awaited and folded: a CacheFailure used to be dropped on
        // the floor, so history could stop recording while the dashboard kept
        // reporting success. Awaiting it also closes the race where a fast tab
        // tap read SharedPreferences before the write landed.
        final persisted = await _persistToHistory(scanResult);

        emit(WifiScanSuccess(
          scanResult,
          permission: permission,
          historySaved: persisted.saved,
          historyWarning: persisted.warning,
        ));
      },
    );
  }

  Future<_HistoryWrite> _persistToHistory(ScanResult result) async {
    final info = result.wifiInfo;
    final now = result.timestamp;

    // Dedupe only on identity that was actually measured. When the OS
    // discloses neither SSID nor BSSID — an iPhone without the hotspot
    // entitlement in force, or Android returning `<unknown ssid>` and the
    // redacted BSSID — every network would share the key `?|?`, and two scans
    // of two genuinely different networks would collide and silently drop the
    // second. The addresses are a weaker identity, but a real one.
    final identity = <String>[
      if (info.bssid != null) 'bssid:${info.bssid}',
      if (info.ssid != null) 'ssid:${info.ssid}',
      if (info.gatewayIp != null) 'gw:${info.gatewayIp}',
      if (info.ipAddress != null) 'ip:${info.ipAddress}',
    ];
    final key = identity.isEmpty ? null : identity.join('|');
    final previousAt = _lastPersistedAt;

    if (key != null &&
        key == _lastPersistedKey &&
        previousAt != null &&
        now.difference(previousAt) < _kDuplicateScanWindow) {
      return const _HistoryWrite(saved: false, warning: null);
    }

    final entry = ScanHistoryEntry(
      id: now.microsecondsSinceEpoch.toString(),
      timestamp: now,
      ssid: info.ssid,
      bssid: info.bssid,
      securityType: info.securityType,
      score: result.scoreValue,
      ipAddress: info.ipAddress,
      band: info.band,
      channel: info.channel,
      signalDbm: info.signalDbm,
      checksPassed: result.passedCount,
      checksFailed: result.failedCount,
      checksUnavailable: result.unavailableCount,
    );

    final saved = await _saveScanResult(entry);

    return saved.fold(
      (failure) => _HistoryWrite(saved: false, warning: failure.message),
      (_) {
        _lastPersistedKey = key;
        _lastPersistedAt = key == null ? null : now;
        return const _HistoryWrite(saved: true, warning: null);
      },
    );
  }
}

/// Outcome of the history write: whether a new entry landed, and why not.
class _HistoryWrite {
  const _HistoryWrite({required this.saved, required this.warning});

  final bool saved;
  final String? warning;
}
