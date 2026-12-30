import 'package:dio/dio.dart';

import '../timing.dart';
import 'events.dart';
import 'measurement.dart';
import 'shared_interceptor.dart';

const observationMetadataKey = 'netora.observability.context';

// Internal logical state; no raw request/response/cause or caller ID retained.
final class RequestObservation {
  RequestObservation(this.config, this.clock, this.method, {Duration? started})
    : requestId = generateCorrelationId(),
      started = started ?? sampleTime(clock);
  final ObservabilityConfig config;
  final MonotonicClock clock;
  final String method;
  final String requestId;
  final Duration? started;
  int attempts = 0;
  int retries = 0;
  Duration waiting = Duration.zero;
  final Set<_Attempt> _pending = {};
  void finishPending(NetworkOutcome outcome, int? status) {
    for (final attempt in List<_Attempt>.of(_pending)) {
      _completeAttempt(attempt, outcome, status);
    }
  }

  void _completeAttempt(_Attempt attempt, NetworkOutcome outcome, int? status) {
    if (!_pending.remove(attempt)) return;
    if (status != null) log(NetworkLogKind.responseReceived, status: status);
    metric(
      NetworkMetricKind.attemptCompleted,
      outcome,
      status: status,
      attemptDuration: observedDuration(clock, attempt.started),
    );
  }

  void log(
    NetworkLogKind kind, {
    int? status,
    Duration? delay,
    NetworkFailureCategory? failure,
  }) {
    if (config.enableLogging) {
      deliverSafe(
        config.logger,
        NetworkLogEvent(
          kind: kind,
          requestId: requestId,
          method: method,
          attempts: attempts,
          retries: retries,
          statusCode: status,
          duration: observedDuration(clock, started),
          delay: delay,
          failure: failure,
        ),
      );
    }
  }

  void metric(
    NetworkMetricKind kind,
    NetworkOutcome outcome, {
    int? status,
    Duration? attemptDuration,
  }) {
    if (config.enableMetrics) {
      deliverSafe(
        config.metricsObserver,
        NetworkMetrics(
          kind: kind,
          requestId: requestId,
          attemptCount: attempts,
          retryCount: retries,
          outcome: outcome,
          statusCode: status,
          totalDuration: observedDuration(clock, started),
          retryWaitingDuration: waiting,
          attemptDuration: attemptDuration,
        ),
      );
    }
  }

  @override
  String toString() => 'RequestObservation($requestId)';
}

final class _Attempt {
  _Attempt(this.context, this.started);
  final RequestObservation context;
  final Duration? started;
}

// Shared, configuration-free transport tracker. Put before AuthInterceptor so
// rejected 401 attempts finish before auth handles replay. All callbacks are
// selected exclusively from each logical request's private metadata context.
final class AttemptObserverInterceptor extends Interceptor
    with SharedInterceptor {
  final Expando<_Attempt> _attempts = Expando<_Attempt>();
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final context = options.extra[observationMetadataKey];
    if (context is RequestObservation) {
      context.attempts++;
      final attempt = _Attempt(context, sampleTime(context.clock));
      _attempts[options] = attempt;
      context._pending.add(attempt);
    }
    handler.next(options);
  }

  void _finish(RequestOptions options, NetworkOutcome outcome, int? status) {
    final attempt = _attempts[options];
    if (attempt == null) return;
    _attempts[options] = null;
    attempt.context._completeAttempt(attempt, outcome, status);
  }

  @override
  void onResponse(
    Response<Object?> response,
    ResponseInterceptorHandler handler,
  ) {
    _finish(
      response.requestOptions,
      NetworkOutcome.success,
      response.statusCode,
    );
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _finish(
      err.requestOptions,
      err.type == DioExceptionType.cancel
          ? NetworkOutcome.cancelled
          : NetworkOutcome.failure,
      err.response?.statusCode,
    );
    handler.next(err);
  }
}
