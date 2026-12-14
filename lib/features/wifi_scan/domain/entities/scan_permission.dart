import 'package:equatable/equatable.dart';

/// The permissions the radio read is gated behind.
///
/// Named by what they are rather than by how they are labelled, so the display
/// wording lives in the string table and the domain carries the identity.
///
/// Location is the only one, on both platforms. Android's
/// NEARBY_WIFI_DEVICES (API 33) used to be listed too, but it gates Wi-Fi
/// Aware, Wi-Fi Direct, RTT and local-only hotspots, not scan results or the
/// connected network's name: those are gated by location alone, fine
/// location from Android 10 on. Requiring it also broke every phone on
/// Android 12 or older, where the permission does not exist and is reported
/// refused without a dialog.
enum ScanPermissionKind { location }

/// What is standing between SpotSafe and the radio.
///
/// Each value needs a different action from the user, so they are distinguished
/// rather than collapsed into one "denied": the location *service* is a
/// device-wide switch that no app-settings page can flip, a plain denial can be
/// asked again, and a permanent denial can only be reversed in system settings.
///
/// [approximate] is iPhone only: location is allowed, but with Precise
/// Location off, and iOS then withholds the network name and security type.
/// The prompt cannot ask again, so like a permanent denial only the settings
/// page can fix it. Android reports the same shortfall as [denied], because
/// its status check already requires fine location.
enum ScanPermissionProblem { serviceOff, denied, permanentlyDenied, approximate }

/// The live answer the OS gave about the scan permissions.
///
/// A refusal no longer aborts the scan: the five network probes touch no
/// permission-gated API, so they still run and the radio-derived checks report
/// themselves unavailable. This object is what lets the UI say so.
class ScanPermission extends Equatable {
  const ScanPermission({
    required this.granted,
    this.problem,
    this.missing = const <ScanPermissionKind>[],
  });

  /// Everything the radio read needs was granted.
  const ScanPermission.granted()
      : granted = true,
        problem = null,
        missing = const <ScanPermissionKind>[];

  final bool granted;

  /// Null exactly when [granted] is true.
  final ScanPermissionProblem? problem;

  /// The permissions that actually came back refused, in request order.
  final List<ScanPermissionKind> missing;

  @override
  List<Object?> get props => [granted, problem, missing];
}
