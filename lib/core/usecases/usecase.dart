import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../error/failures.dart';

/// Base interface for all use cases.
///
/// [Type] is the return type on success.
/// [Params] is the input parameters type. Use [NoParams] when no input needed.
abstract interface class UseCase<T, Params> {
  Future<Either<Failure, T>> call(Params params);
}

/// Sentinel type for use cases that require no input parameters.
class NoParams extends Equatable {
  const NoParams();

  @override
  List<Object?> get props => [];
}
