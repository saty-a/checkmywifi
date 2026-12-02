part of 'security_report_bloc.dart';

sealed class SecurityReportEvent extends Equatable {
  const SecurityReportEvent();
}

final class SecurityReportLoaded extends SecurityReportEvent {
  const SecurityReportLoaded(this.result);
  final ScanResult result;
  @override
  List<Object?> get props => [result];
}
