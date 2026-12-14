import 'dart:developer' as developer;

import 'package:dartz/dartz.dart' show Either;
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

import '../../domain/entities/scan_permission.dart';
import '../../domain/entities/scan_result.dart';
import '../../domain/entities/security_verdict.dart';
import '../../domain/repositories/scan_permission_gate.dart';
import '../../domain/usecases/perform_wifi_scan_usecase.dart';
import '../../../history/domain/entities/scan_history_entry.dart';
import '../../../history/domain/usecases/get_scan_history_usecase.dart';
import '../../../history/domain/usecases/save_scan_result_usecase.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/usecases/usecase.dart';

part 'wifi_scan_event.dart';
part 'wifi_scan_state.dart';

/// Two consecutive scans of the same network with the same result inside this
/// window are the same observation, so only the first is written to history.
/// Without it, history counts navigation instead of scanning.
const _kDuplicateScanWindow = Duration(minutes: 2);

/// How old a result may be when the app returns to the front before it is
/// measured again. Long enough for a glance at a notification, shorter than
/// it takes to join another network and come back. It also keeps automatic
/// rescans within the four access-point scans Android allows an app in two
/// minutes.
const _kResumeRescanAge = Duration(seconds: 30);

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
///
/// Only one scan runs at a time. A start that arrives while a scan is running
/// is dropped rather than queued: whoever sent it (a pull-to-refresh, a second
/// tap on "Scan Again") is waiting for the result already on its way, and two
/// scans racing each other could let the older result land last.
@lazySingleton
class WifiScanBloc extends Bloc<WifiScanEvent, WifiScanState> {
  WifiScanBloc(
    this._performScan,
    this._saveScanResult,
    this._getScanHistory,
    this._permissions,
  ) : super(const WifiScanInitial()) {
    on<WifiScanStarted>(_onScanStarted);
    on<WifiScanPermissionRequested>(_onPermissionRequested);
    on<WifiScanAppResumed>(_onAppResumed);
    on<WifiScanHistoryCleared>(_onHistoryCleared);
  }

  final PerformWifiScanUseCase _performScan;
  final SaveScanResultUseCase _saveScanResult;
  final GetScanHistoryUseCase _getScanHistory;
  final ScanPermissionGate _permissions;

  /// What the newest history entry observed, and when: the last one this bloc
  /// wrote, or before it has written any, the newest one in storage.
  String? _lastPersistedKey;
  DateTime? _lastPersistedAt;

  /// Whether the two fields above have been filled from storage since the
  /// app started. Until they are, they are empty, and the first scan after
  /// every start would be written even when it repeats the newest entry.
  bool _filterSeeded = false;

  /// True until the first scan since the app started has begun. Nobody asked
  /// for that scan: the dashboard starts it. It is recorded like an automatic
  /// one, so History does not count how often the app was opened.
  bool _firstScan = true;

  /// Bumped by every history erase. A write that was already in flight when
  /// the erase landed may have been deleted by it, so it must not re-arm the
  /// duplicate filter: the worst case is then one duplicate row, never a
  /// rescan that is skipped as a repeat of a row that no longer exists.
  int _historyGeneration = 0;

  /// True from the moment a scan starts until it has emitted its outcome. A
  /// flag rather than a check on [state]: should a state ever be left behind
  /// as "in progress", a state check would refuse every scan after it.
  bool _scanRunning = false;

  /// Reads the permission state without prompting, then scans with whatever
  /// it found. A denial narrows the scan; it never cancels it.
  Future<void> _onScanStarted(
          WifiScanStarted event, Emitter<WifiScanState> emit) =>
      _runScan(emit, prompt: false);

  /// Fires the real system prompt, then scans. Bound to the "Grant permission"
  /// control on every screen that can show one, so a user on the Reports tab
  /// is no longer stuck with a button that re-runs a scan which cannot help.
  Future<void> _onPermissionRequested(
          WifiScanPermissionRequested event, Emitter<WifiScanState> emit) =>
      _runScan(emit, prompt: true);

  /// Measures again when the result on screen may no longer describe the
  /// current network: it has aged, the last scan failed, or the user changed
  /// a permission while away. Never prompts, and leaves the first scan to the
  /// dashboard.
  Future<void> _onAppResumed(
      WifiScanAppResumed event, Emitter<WifiScanState> emit) async {
    final last = state;
    final due = switch (last) {
      WifiScanInitial() || WifiScanInProgress() => false,
      WifiScanFailure() => true,
      WifiScanSuccess(:final result, :final permission) =>
        _isOld(result.timestamp) || await _permissionChanged(permission),
    };
    // Another scan may have run while the permission state was being read.
    if (due && identical(state, last)) {
      await _runScan(emit, prompt: false, automatic: true);
    }
  }

  /// A result stamped later than now means the clock moved back, so its age
  /// is unknown and it counts as old.
  static bool _isOld(DateTime timestamp) {
    final age = DateTime.now().difference(timestamp);
    return age.isNegative || age >= _kResumeRescanAge;
  }

  /// False when the state cannot be read: nothing then shows it changed.
  Future<bool> _permissionChanged(ScanPermission before) async {
    final now = await _resolvePermission(prompt: false);
    return now != null && now != before;
  }

  /// Forgets the entry this bloc last wrote, because the erase deleted it.
  void _onHistoryCleared(
      WifiScanHistoryCleared event, Emitter<WifiScanState> emit) {
    _lastPersistedKey = null;
    _lastPersistedAt = null;
    // Storage is empty now, so there is nothing left to read the filter from.
    _filterSeeded = true;
    _historyGeneration++;
  }

  /// Every path out of here emits a final state, so the screens never sit on
  /// "Scanning…" with no way to retry.
  Future<void> _runScan(
    Emitter<WifiScanState> emit, {
    required bool prompt,
    bool automatic = false,
  }) async {
    if (_scanRunning) return;
    _scanRunning = true;
    // A first scan that prompts was asked for by the user, so it stays manual.
    final unrequested = automatic || (_firstScan && !prompt);
    _firstScan = false;
    ScanPermission? permission;
    try {
      emit(const WifiScanInProgress());

      permission = await _resolvePermission(prompt: prompt);
      if (permission == null) {
        // No permission state to label the result with, and none to guess:
        // the failure screen offers Retry alone.
        emit(const WifiScanFailure(AppStrings.scanPermissionUnreadable));
        return;
      }

      await _scan(emit, permission, automatic: unrequested);
    } catch (error, stackTrace) {
      // The use cases fold their failures into an Either, so nothing here is
      // expected to throw. If something does anyway, it is reported, and the
      // user gets a Retry instead of a spinner that never ends. A permission
      // state already read is kept, so a shortfall still gets its prompt.
      addError(error, stackTrace);
      final known = permission;
      emit(known == null
          ? const WifiScanFailure(AppStrings.scanInterrupted)
          : WifiScanFailure(AppStrings.scanInterrupted, known));
    } finally {
      _scanRunning = false;
    }
  }

  /// The permission state the scan is labelled with, as the system reports it
  /// after any prompt.
  ///
  /// The prompt's own answer is not used. For location, permission_handler
  /// returns the result of the coarse request, so "Approximate" comes back as
  /// granted, while the status read reports the precise permission the radio
  /// read needs.
  ///
  /// The prompt throws when another permission request is already on screen,
  /// or when no activity is attached. The status read still answers then, so
  /// the scan goes ahead with what it says. Null only when the read fails as
  /// well.
  Future<ScanPermission?> _resolvePermission({required bool prompt}) async {
    if (prompt) {
      try {
        await _permissions.request();
      } catch (error, stackTrace) {
        developer.log(
          'The permission prompt failed; reading the current state instead.',
          name: 'WifiScanBloc',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    try {
      return await _permissions.read();
    } catch (error, stackTrace) {
      developer.log(
        'The permission state could not be read.',
        name: 'WifiScanBloc',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<void> _scan(
    Emitter<WifiScanState> emit,
    ScanPermission permission, {
    required bool automatic,
  }) async {
    final result = await _performScan(const NoParams());

    await result.fold(
      (failure) async => emit(WifiScanFailure(failure.message, permission)),
      (scanResult) async {
        // The save is awaited and folded: a CacheFailure used to be dropped on
        // the floor, so history could stop recording while the dashboard kept
        // reporting success. Awaiting it also closes the race where a fast tab
        // tap read SharedPreferences before the write landed.
        final persisted =
            await _persistToHistory(scanResult, automatic: automatic);

        emit(WifiScanSuccess(
          scanResult,
          permission: permission,
          historySaved: persisted.saved,
          historyWarning: persisted.warning,
        ));
      },
    );
  }

  /// What two scans must share to count as one observation, or null when the
  /// scan must always be written.
  ///
  /// The network has to be named by an SSID or a BSSID. When the OS discloses
  /// neither — an iPhone without the hotspot entitlement in force, or Android
  /// returning `<unknown ssid>` and the redacted BSSID — the addresses alone
  /// are no identity: two different routers with the same factory gateway and
  /// lease would share a key, and the second network would silently go
  /// unrecorded. The addresses still narrow a named network.
  ///
  /// The result is part of the key. A rescan after signing in to a captive
  /// portal, or one that newly finds an evil twin, is a new observation even
  /// inside the window, and skipping it would leave History showing the stale
  /// verdict.
  @visibleForTesting
  static String? historyDedupeKey(ScanResult result) {
    final info = result.wifiInfo;
    if (info.ssid == null && info.bssid == null) return null;
    return _observationOf(result);
  }

  /// The network and the result of a scan, as one comparable string. For an
  /// unnamed network it holds the addresses alone, which do not identify it.
  static String _observationOf(ScanResult result) {
    final info = result.wifiInfo;
    return _observation(
      bssid: info.bssid,
      ssid: info.ssid,
      ipAddress: info.ipAddress,
      verdict: result.verdict.level,
      score: result.scoreValue,
    );
  }

  /// The same string for a stored entry, so a scan can be compared with an
  /// entry written before the app last started. An entry from before the
  /// verdict existed has none, and so matches no scan.
  static String _observationOfEntry(ScanHistoryEntry entry) => _observation(
        bssid: entry.bssid,
        ssid: entry.ssid,
        ipAddress: entry.ipAddress,
        verdict: entry.verdict,
        score: entry.score,
      );

  /// Built only from what a history entry stores. The gateway address was
  /// part of it once; entries do not keep it, and the device's own address
  /// already narrows a named network.
  static String _observation({
    required String? bssid,
    required String? ssid,
    required String? ipAddress,
    required VerdictLevel? verdict,
    required int? score,
  }) =>
      <String>[
        if (bssid != null) 'bssid:$bssid',
        if (ssid != null) 'ssid:$ssid',
        if (ipAddress != null) 'ip:$ipAddress',
        'verdict:${verdict?.name}',
        'score:$score',
      ].join('|');

  /// Fills the duplicate filter from the newest stored entry, once per start.
  ///
  /// A read that fails leaves the filter as it is and is tried again before
  /// the next write: the worst case is one repeated entry, as before.
  Future<void> _seedFilterFromHistory() async {
    if (_filterSeeded) return;
    final generation = _historyGeneration;
    final Either<Failure, List<ScanHistoryEntry>> stored;
    try {
      stored = await _getScanHistory(const NoParams());
    } catch (error, stackTrace) {
      // The scan succeeded; a history read must not turn it into a failure.
      developer.log(
        'History could not be read to compare the scan with its newest entry.',
        name: 'WifiScanBloc',
        error: error,
        stackTrace: stackTrace,
      );
      return;
    }
    // Erased while the read was in flight: what it returned is gone, and the
    // erase has already marked the filter as filled.
    if (_filterSeeded || generation != _historyGeneration) return;

    stored.fold(
      (failure) => developer.log(
        'History could not be read to compare the scan with its newest '
        'entry: ${failure.message}',
        name: 'WifiScanBloc',
      ),
      (entries) {
        _filterSeeded = true;
        if (entries.isEmpty) return;
        // The newest by time, whatever order storage returns them in.
        final newest = entries.reduce(
            (a, b) => b.timestamp.isAfter(a.timestamp) ? b : a);
        _lastPersistedKey = _observationOfEntry(newest);
        _lastPersistedAt = newest.timestamp;
      },
    );
  }

  /// Whether [result] only repeats the newest entry in History.
  ///
  /// The user asked for a manual scan, so it is skipped only inside the
  /// window and only for a network that has a name. Nobody asked for an
  /// [automatic] one, so it is skipped however much later it runs, and for an
  /// unnamed network too: otherwise History would count how often the app was
  /// opened.
  bool _repeatsLastEntry(ScanResult result, {required bool automatic}) {
    final previousAt = _lastPersistedAt;
    if (previousAt == null || _observationOf(result) != _lastPersistedKey) {
      return false;
    }
    if (automatic) return true;
    if (historyDedupeKey(result) == null) return false;
    // A negative gap means the clock moved back between the two scans; how
    // far apart they really are is then unknown, so the scan is written.
    final elapsed = result.timestamp.difference(previousAt);
    return !elapsed.isNegative && elapsed < _kDuplicateScanWindow;
  }

  Future<_HistoryWrite> _persistToHistory(
    ScanResult result, {
    required bool automatic,
  }) async {
    await _seedFilterFromHistory();
    if (_repeatsLastEntry(result, automatic: automatic)) {
      return const _HistoryWrite(saved: false, warning: null);
    }

    final info = result.wifiInfo;
    final now = result.timestamp;

    final entry = ScanHistoryEntry(
      id: now.microsecondsSinceEpoch.toString(),
      timestamp: now,
      ssid: info.ssid,
      bssid: info.bssid,
      securityType: info.securityType,
      score: result.scoreValue,
      verdict: result.verdict.level,
      ipAddress: info.ipAddress,
      band: info.band,
      channel: info.channel,
      signalDbm: info.signalDbm,
      checksPassed: result.passedCount,
      checksFailed: result.failedCount,
      checksUnavailable: result.unavailableCount,
      unavailableByCause: UnavailableCounts(
        unmeasurable: result.unmeasurableCount,
        unconfirmed: result.unconfirmedCount,
        notOverWifi: result.notOverWifiCount,
        blocked: result.blockedCount,
      ),
    );

    final generation = _historyGeneration;
    final saved = await _saveScanResult(entry);

    return saved.fold(
      (failure) => _HistoryWrite(saved: false, warning: failure.message),
      (_) {
        if (generation == _historyGeneration) {
          _lastPersistedKey = _observationOf(result);
          _lastPersistedAt = now;
        }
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
