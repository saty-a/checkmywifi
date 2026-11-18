import '../../domain/entities/security_check.dart';

class SecurityCheckModel extends SecurityCheck {
  const SecurityCheckModel({
    required super.kind,
    required super.name,
    required super.status,
    required super.detail,
    super.cause,
    super.credit,
    super.present,
    super.latencyMs,
    super.minLatencyMs,
    super.jitterMs,
  });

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

  /// A readout rather than a verdict: reported to the user, excluded from both
  /// the score and the passed/failed tally.
  const SecurityCheckModel.informational({
    required super.kind,
    required super.name,
    required super.detail,
    required super.present,
  }) : super(status: SecurityCheckStatus.informational);
}
