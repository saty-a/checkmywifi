part of 'history_bloc.dart';

sealed class HistoryState extends Equatable {
  const HistoryState();
}

final class HistoryInitial extends HistoryState {
  const HistoryInitial();
  @override
  List<Object?> get props => [];
}

final class HistoryLoading extends HistoryState {
  const HistoryLoading();
  @override
  List<Object?> get props => [];
}

final class HistoryLoaded extends HistoryState {
  const HistoryLoaded(this.entries, {this.justCleared = false});

  final List<ScanHistoryEntry> entries;

  /// True only for the empty list emitted straight after a successful erase,
  /// so the page can confirm the deletion once instead of on every reload.
  final bool justCleared;

  @override
  List<Object?> get props => [entries, justCleared];
}

final class HistoryFailure extends HistoryState {
  const HistoryFailure(this.message);
  final String message;
  @override
  List<Object?> get props => [message];
}
