part of 'history_bloc.dart';

sealed class HistoryEvent extends Equatable {
  const HistoryEvent();
}

final class HistoryLoadRequested extends HistoryEvent {
  const HistoryLoadRequested();
  @override
  List<Object?> get props => [];
}

/// Deletes every stored scan from the device.
final class HistoryClearRequested extends HistoryEvent {
  const HistoryClearRequested();
  @override
  List<Object?> get props => [];
}
