part of 'dio_client.dart';

void _recordOutcome(
  RequestObservation? observation,
  int? status, {
  Object? error,
  bool cancelled = false,
}) {
  if (observation == null) return;
  final outcome = cancelled
      ? NetworkOutcome.cancelled
      : error == null
      ? NetworkOutcome.success
      : NetworkOutcome.failure;
  observation.finishPending(outcome, status);
  if (error != null) {
    observation.log(
      cancelled
          ? NetworkLogKind.requestCancelled
          : NetworkLogKind.requestFailed,
      status: status,
      failure: _failureCategory(error),
    );
  }
  observation.metric(
    NetworkMetricKind.requestCompleted,
    outcome,
    status: status,
  );
  observation.log(NetworkLogKind.requestCompleted, status: status);
}

NetworkFailureCategory _failureCategory(Object error) {
  if (error is AuthenticationException) {
    return NetworkFailureCategory.authentication;
  }
  if (error is RequestCancelledException) {
    return NetworkFailureCategory.cancelled;
  }
  if (error is BadResponseException) return NetworkFailureCategory.http;
  if (error is ConnectionException) return NetworkFailureCategory.connection;
  if (error is CertificateException) {
    return NetworkFailureCategory.certificate;
  }
  if (error is ConnectionTimeoutException ||
      error is SendTimeoutException ||
      error is ReceiveTimeoutException ||
      error is TransformTimeoutException) {
    return NetworkFailureCategory.timeout;
  }
  if (error is Error) return NetworkFailureCategory.programming;
  return NetworkFailureCategory.unknown;
}
