import '../../domain/entities/security_check.dart';

class SecurityCheckModel extends SecurityCheck {
  const SecurityCheckModel({
    required super.kind,
    required super.name,
    required super.status,
    required super.detail,
    super.cause,
    super.severity,
    super.credit,
    super.ungraded,
    super.present,
    super.latencyMs,
    super.minLatencyMs,
    super.jitterMs,
  });

  /// Shorthand for a measured failure. [severity] is mandatory because it
  /// decides the verdict: a critical failure makes the network "not secure",
  /// a warning only asks for caution.
  const SecurityCheckModel.failed({
    required super.kind,
    required super.name,
    required super.detail,
    required FindingSeverity severity,
  }) : super(status: SecurityCheckStatus.failed, severity: severity);

  /// Shorthand for a check that could not run.
  ///
  /// [cause] is mandatory because it decides what the score does with it: a
  /// platform or permission limit is excluded from the score entirely, while a
  /// network that blocked the probe keeps the weight and earns none of it.
  const SecurityCheckModel.unavailable({
    required super.kind,
    required super.name,
    required super.detail,
    required UnavailableCause cause,
  }) : super(status: SecurityCheckStatus.unavailable, cause: cause);

  /// The same check with a different detail sentence — used when a second
  /// source (an operating-system flag, Private DNS) adds to what the probe
  /// itself observed without changing its verdict.
  factory SecurityCheckModel.withDetail(SecurityCheck check, String detail) =>
      SecurityCheckModel(
        kind: check.kind,
        name: check.name,
        status: check.status,
        detail: detail,
        cause: check.cause,
        severity: check.severity,
        credit: check.credit,
        ungraded: check.ungraded,
        present: check.present,
        latencyMs: check.latencyMs,
        minLatencyMs: check.minLatencyMs,
        jitterMs: check.jitterMs,
      );

  /// A readout rather than a verdict: reported to the user, excluded from both
  /// the score and the passed/failed tally.
  const SecurityCheckModel.informational({
    required super.kind,
    required super.name,
    required super.detail,
    required super.present,
  }) : super(status: SecurityCheckStatus.informational);
}
