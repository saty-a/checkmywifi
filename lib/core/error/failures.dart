import 'package:equatable/equatable.dart';

/// Base sealed class for all domain-layer failures.
sealed class Failure extends Equatable {
  final String message;

  const Failure(this.message);

  @override
  List<Object> get props => [message];
}

/// Failure when the WiFi scan itself cannot produce a result.
///
/// There is no PermissionFailure: a refused permission no longer stops a scan,
/// it narrows one. What was measured is still returned, and the ScanPermission
/// carried on the scan state is what tells the UI to offer the prompt.
final class ScanFailure extends Failure {
  const ScanFailure([super.message = 'WiFi scan failed.']);
}

/// Failure when reading from or writing to local cache fails.
final class CacheFailure extends Failure {
  const CacheFailure([super.message = 'Local storage error.']);
}
