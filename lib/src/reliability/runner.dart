import 'package:dio/dio.dart';

import '../auth/contracts.dart';
import '../errors.dart';
import '../replay.dart';
import '../timing.dart';
import '../cancellation.dart';
import '../observability/events.dart';
import '../observability/measurement.dart';
import '../observability/tracker.dart';
import 'retry.dart';
import 'retry_after.dart';
import '../transfer/execution.dart';

// Internal per-logical execution, outside Dio's auth error/replay chain.
final class RequestExecution {
  RequestExecution({
    required this.dio,
    required this.errorMapper,
    required this.config,
    required this.clock,
    required this.token,
    required this.delayCancellation,
    required this.started,
    required this.settings,
    this.observation,
    this.checkSession,
  });
  final Dio dio;
  final DioErrorMapper errorMapper;
  final RetryConfig config;
  final MonotonicClock clock;
  final CancelToken token;
  final RequestCancellation delayCancellation;
  final Duration started;
  final RetryRequestSettings settings;
  final RequestObservation? observation;
  final void Function()? checkSession;
  bool isWaiting = false;
  int retries = 0;

  Never _fail(DioException error, StackTrace trace) {
    if (error.requestOptions.extra[transferExecutionKey] is TransferExecution &&
        error.error is Error) {
      final programming = error.error as Error;
      Error.throwWithStackTrace(programming, programming.stackTrace ?? trace);
    }
    Error.throwWithStackTrace(errorMapper.map(error, trace), trace);
  }

  void _checkCancellation() {
    if (token.isCancelled) {
      _fail(token.cancelError!, token.cancelError!.stackTrace);
    }
  }

  // Also fence the response/decoder boundary after Dio has finished its pipeline.
  void checkActive() {
    _checkCancellation();
    checkSession?.call();
  }

  RetryFailureKind? _kind(DioException error) => switch (error.type) {
    DioExceptionType.connectionError => RetryFailureKind.connection,
    DioExceptionType.connectionTimeout => RetryFailureKind.connectionTimeout,
    DioExceptionType.sendTimeout => RetryFailureKind.sendTimeout,
    DioExceptionType.receiveTimeout => RetryFailureKind.receiveTimeout,
    DioExceptionType.transformTimeout => RetryFailureKind.transformTimeout,
    DioExceptionType.badResponse => RetryFailureKind.http,
    _ => null,
  };

  bool _eligible(DioException error, RequestOptions base) {
    if (!config.enabled ||
        settings.allowReplay == false ||
        !(base.extra[transferExecutionKey] is TransferExecution
            ? (base.extra[transferExecutionKey] as TransferExecution).replayable
            : isReplayableBody(base.data)) ||
        error.error is Error ||
        error.error is AuthenticationException ||
        error.error is RequestCancelledException ||
        error.error is CertificateException) {
      return false;
    }
    final auth = base.extra[authRequestSettingsKey];
    if (auth is AuthRequestSettings && auth.allowReplay == false) return false;
    final kind = _kind(error);
    if (kind == null) return false;
    final status = error.response?.statusCode;
    if (kind == RetryFailureKind.http) {
      if (status == null ||
          const {400, 401, 403, 404, 422}.contains(status) ||
          !config.retryableStatuses.contains(status)) {
        return false;
      }
    } else if (!config.retryableFailures.contains(kind)) {
      return false;
    }
    return config.policy.shouldRetry(
      RetryContext(
        method: base.method,
        failure: kind,
        retries: retries,
        statusCode: status,
        allowReplay: settings.allowReplay,
      ),
    );
  }

  bool _budgetAllows(Duration delay) {
    final budget = config.maxTotalRetryDuration;
    if (budget == null) return true;
    final used = elapsedSince(clock, started);
    return used < budget && delay <= budget - used;
  }

  Future<Response<Object?>> run(RequestOptions base) async {
    while (true) {
      _checkCancellation();
      checkSession?.call();
      final attempt = base.copyWith(
        headers: Map<String, Object?>.of(base.headers),
        queryParameters: Map<String, Object?>.of(base.queryParameters),
        extra: Map<String, Object?>.of(base.extra),
      );
      final transfer = base.extra[transferExecutionKey];
      if (transfer is TransferExecution && transfer.streamResponse) {
        attempt.cancelToken = transfer.responseToken(token);
      }
      if (transfer is TransferExecution && transfer.buildBody != null) {
        attempt.data = await transfer.control.wait(
          transfer.buildBody!(transfer.control),
        );
        checkActive();
      }
      if (retries > 0) observation?.log(NetworkLogKind.retryAttempted);
      try {
        return await fetchAttempt(dio, attempt);
      } on DioException catch (error, trace) {
        _checkCancellation();
        if (!_eligible(error, base)) _fail(error, trace);
        if (retries >= config.maxRetries) {
          observation?.log(
            NetworkLogKind.retryExhausted,
            status: error.response?.statusCode,
          );
          _fail(error, trace);
        }
        var delay = const ExponentialBackoff().delay(config, retries);
        if (config.respectRetryAfter) {
          String? header;
          for (final entry
              in error.response?.headers.map.entries ??
                  <MapEntry<String, List<String>>>[]) {
            if (entry.key.toLowerCase() == 'retry-after' &&
                entry.value.isNotEmpty) {
              header = entry.value.first;
              break;
            }
          }
          final serverDelay = const RetryAfterParser().parse(
            header,
            now: config.utcNow(),
          );
          // Never cap a server minimum and then retry early. Return the final
          // error instead when the required wait exceeds the configured cap.
          if (serverDelay != null && serverDelay > config.maxDelay) {
            observation?.log(
              NetworkLogKind.retryExhausted,
              status: error.response?.statusCode,
            );
            _fail(error, trace);
          }
          if (serverDelay != null && serverDelay > delay) delay = serverDelay;
        }
        if (!_budgetAllows(delay)) {
          observation?.log(
            NetworkLogKind.retryExhausted,
            status: error.response?.statusCode,
          );
          _fail(error, trace);
        }
        checkSession?.call();
        _checkCancellation();
        observation?.log(
          NetworkLogKind.retryScheduled,
          status: error.response?.statusCode,
          delay: delay,
        );
        final waitStart = observation == null ? null : sampleTime(clock);
        isWaiting = true;
        try {
          await config.scheduler.wait(delay, delayCancellation);
        } catch (failure, failureTrace) {
          if (token.isCancelled) _fail(token.cancelError!, failureTrace);
          Error.throwWithStackTrace(failure, failureTrace);
        } finally {
          isWaiting = false;
          observation?.waiting += observedDuration(clock, waitStart);
        }
        _checkCancellation();
        checkSession?.call();
        if (!_budgetAllows(Duration.zero)) {
          observation?.log(
            NetworkLogKind.retryExhausted,
            status: error.response?.statusCode,
          );
          _fail(error, trace);
        }
        retries++;
        if (observation != null) observation!.retries = retries;
      }
    }
  }
}
