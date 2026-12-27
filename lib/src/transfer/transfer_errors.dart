import '../errors.dart';

enum TransferFailure {
  source,
  destination,
  unsupportedSource,
  resume,
  integrity,
}

// Message/diagnostics exclude paths, filenames, content and raw causes.
final class TransferException extends NetworkException {
  const TransferException(this.failure, {super.cause, super.stackTrace})
    : super('File transfer failed');
  final TransferFailure failure;
  @override
  Map<String, Object?> toDiagnostics() => {
    ...super.toDiagnostics(),
    'failure': failure.name,
  };
}

// Both failures remain inspectable. Raw causes are excluded from diagnostics.
final class TransferCleanupException extends NetworkException {
  TransferCleanupException({
    required this.primaryFailure,
    required Iterable<Object> cleanupFailures,
    StackTrace? trace,
  }) : cleanupFailures = List.unmodifiable(cleanupFailures),
       super(
         'Transfer cleanup failed',
         cause: primaryFailure ?? cleanupFailures.first,
         stackTrace: trace,
         statusCode: primaryFailure is NetworkException
             ? primaryFailure.statusCode
             : null,
       );
  final Object? primaryFailure;
  final List<Object> cleanupFailures;
}

Future<T> transferIo<T>(
  TransferFailure kind,
  Future<T> Function() action,
) async {
  try {
    return await action();
  } on Error {
    rethrow;
  } on NetworkException {
    rethrow;
  } catch (error, trace) {
    Error.throwWithStackTrace(
      TransferException(kind, cause: error, stackTrace: trace),
      trace,
    );
  }
}
