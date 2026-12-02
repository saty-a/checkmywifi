import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

import '../../../wifi_scan/domain/entities/scan_result.dart';

part 'security_report_event.dart';
part 'security_report_state.dart';

/// Holds the last scan the Reports tab was shown.
///
/// The measurements themselves come from the shell-scoped `WifiScanBloc`; this
/// bloc only remembers the most recent one. That is what lets a rescan started
/// from the report run in place: `WifiScanBloc` drops its result the moment it
/// emits `WifiScanInProgress`, and without this the report would blank out and
/// come back rather than showing the scan running under the figures it is
/// about to replace.
@injectable
class SecurityReportBloc
    extends Bloc<SecurityReportEvent, SecurityReportState> {
  SecurityReportBloc() : super(const SecurityReportInitial()) {
    on<SecurityReportLoaded>(_onLoaded);
  }

  void _onLoaded(
      SecurityReportLoaded event, Emitter<SecurityReportState> emit) {
    emit(SecurityReportReady(event.result));
  }
}
