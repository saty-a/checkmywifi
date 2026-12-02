part of 'security_report_bloc.dart';

sealed class SecurityReportState extends Equatable {
  const SecurityReportState();
}

final class SecurityReportInitial extends SecurityReportState {
  const SecurityReportInitial();
  @override
  List<Object?> get props => [];
}

final class SecurityReportReady extends SecurityReportState {
  const SecurityReportReady(this.result);
  final ScanResult result;
  @override
  List<Object?> get props => [result];
}
