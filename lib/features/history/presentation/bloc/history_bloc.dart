import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

import '../../domain/entities/scan_history_entry.dart';
import '../../domain/usecases/clear_history_usecase.dart';
import '../../domain/usecases/get_scan_history_usecase.dart';
import '../../../../core/usecases/usecase.dart';

part 'history_event.dart';
part 'history_state.dart';

@injectable
class HistoryBloc extends Bloc<HistoryEvent, HistoryState> {
  HistoryBloc(this._getHistory, this._clearHistory)
      : super(const HistoryInitial()) {
    on<HistoryLoadRequested>(_onLoadRequested);
    on<HistoryClearRequested>(_onClearRequested);
  }

  final GetScanHistoryUseCase _getHistory;
  final ClearHistoryUseCase _clearHistory;

  Future<void> _onLoadRequested(
      HistoryLoadRequested event, Emitter<HistoryState> emit) async {
    emit(const HistoryLoading());
    final result = await _getHistory(const NoParams());
    result.fold(
      (failure) => emit(HistoryFailure(failure.message)),
      (entries) => emit(HistoryLoaded(entries)),
    );
  }

  /// Erases every stored scan. The app writes SSIDs, BSSIDs, IP addresses and
  /// timestamps to the device, so the erase path has to be reachable; the
  /// confirmation dialog lives in the page, not here.
  Future<void> _onClearRequested(
      HistoryClearRequested event, Emitter<HistoryState> emit) async {
    emit(const HistoryLoading());
    final result = await _clearHistory(const NoParams());
    result.fold(
      (failure) => emit(HistoryFailure(failure.message)),
      (_) => emit(const HistoryLoaded(<ScanHistoryEntry>[], justCleared: true)),
    );
  }
}
