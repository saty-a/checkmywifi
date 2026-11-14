import 'package:equatable/equatable.dart';

/// The permissions Android gates the radio read behind.
///
/// Named by what they are rather than by how they are labelled, so the display
/// wording lives in the string table and the domain carries the identity.
enum ScanPermissionKind { location, nearbyWifiDevices }

/// What is standing between SpotSafe and the radio.
///
/// Each value needs a different action from the user, so they are distinguished
/// rather than collapsed into one "denied": the location *service* is a
/// device-wide switch that no app-settings page can flip, a plain denial can be
/// asked again, and a permanent denial can only be reversed in system settings.
enum ScanPermissionProblem { serviceOff, denied, permanentlyDenied }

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
