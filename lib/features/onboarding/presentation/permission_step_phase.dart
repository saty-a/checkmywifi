import '../../wifi_scan/domain/entities/scan_permission.dart';

/// What the onboarding permission step last learned from the OS.
///
/// [checking] and [requesting] are transient. Every other value is a real
/// answer from the permission system, so the step never shows a status the
/// OS did not give.
enum PermissionStepPhase {
  checking,
  notRequested,
  requesting,
  granted,
  denied,
  permanentlyDenied,

  /// iPhone: location is allowed, but with Precise Location off.
  approximate,
  serviceOff,
}

/// The step's state transitions, kept out of the widget so they can be
/// tested without a device.
abstract final class PermissionStepTransitions {
  /// The phase once the real system prompt has come back.
  ///
  /// [permission] is what the gate read back after the prompt closed, not
  /// what the prompt itself returned, so an approximate-only grant on
  /// Android lands on [PermissionStepPhase.denied], which is what it is for
  /// Wi-Fi details.
  static PermissionStepPhase afterRequest(ScanPermission permission) {
    if (permission.granted) return PermissionStepPhase.granted;
    return switch (permission.problem) {
      ScanPermissionProblem.serviceOff => PermissionStepPhase.serviceOff,
      ScanPermissionProblem.permanentlyDenied =>
        PermissionStepPhase.permanentlyDenied,
      ScanPermissionProblem.approximate => PermissionStepPhase.approximate,
      ScanPermissionProblem.denied || null => PermissionStepPhase.denied,
    };
  }

  /// The phase after a read that did not prompt: on mount, on resume and on
  /// Retry.
  ///
  /// [requested] says the prompt already ran on this screen. Android reports
  /// the same plain "denied" for "never asked" and "asked and refused", and
  /// the permission dialog itself pauses and resumes the app. Without this, a
  /// fresh refusal was read back on resume as "not requested yet": the
  /// refusal message vanished and the grant button invited a second refusal,
  /// which Android 11 and later make permanent. Once a prompt has run, a read
  /// can still move the step to granted, permanently denied or service off,
  /// because those are new answers, but never back to not requested.
  ///
  /// A read that lands while the prompt is still open changes nothing: the
  /// prompt's own answer is about to arrive and is the one to show.
  static PermissionStepPhase afterRead(
    ScanPermission permission, {
    required PermissionStepPhase current,
    required bool requested,
  }) {
    if (current == PermissionStepPhase.requesting) return current;
    if (permission.granted) return PermissionStepPhase.granted;
    return switch (permission.problem) {
      ScanPermissionProblem.serviceOff => PermissionStepPhase.serviceOff,
      ScanPermissionProblem.permanentlyDenied =>
        PermissionStepPhase.permanentlyDenied,
      ScanPermissionProblem.approximate => PermissionStepPhase.approximate,
      ScanPermissionProblem.denied || null => requested
          ? PermissionStepPhase.denied
          : PermissionStepPhase.notRequested,
    };
  }
}
