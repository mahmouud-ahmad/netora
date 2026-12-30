import 'package:dio/dio.dart';

import 'client.dart';
import 'config.dart';
import 'errors.dart';
import 'auth/interceptor.dart';
import 'auth/contracts.dart';
import 'auth/session.dart';
import 'cancellation.dart';
import 'reliability/retry.dart';
import 'reliability/runner.dart';
import 'observability/events.dart';
import 'observability/tracker.dart';
import 'observability/correlation_guard.dart';
import 'replay.dart';
import 'timing.dart';
import 'transfer/execution.dart';
import 'transfer/response_adapter.dart';
import 'transfer/transfer_errors.dart';
import 'cache/cache_config.dart';
import 'cache/cache_key.dart';
import 'cache/cache_controller.dart';
import 'cache/cache_runtime.dart';

part 'dio_request_options.dart';
part 'dio_request_outcome.dart';

// Internal integration entry point, hidden from the package export.
Future<NetworkResponse<T>> executeTransfer<T>(
  DioApiClient client,
  HttpMethod method,
  String url,
  RequestConfig<T> config,
  TransferExecution transfer,
) => client._request(method, url, config: config, transfer: transfer);

// Builds a Dio transport which consumers may extend with adapters/interceptors.
Dio createDio(NetworkConfig config) => Dio(
  BaseOptions(
    baseUrl: config.baseUrl,
    connectTimeout: config.timeouts.connect,
    sendTimeout: config.timeouts.send,
    receiveTimeout: config.timeouts.receive,
    headers: config.headers,
    contentType: config.contentType,
    responseType: _responseType(config.responseType),
    followRedirects: config.followRedirects,
    maxRedirects: config.maxRedirects,
    validateStatus: config.validateStatus,
  ),
);

ResponseType _responseType(NetworkResponseType type) => switch (type) {
  NetworkResponseType.json => ResponseType.json,
  NetworkResponseType.text => ResponseType.plain,
  NetworkResponseType.bytes => ResponseType.bytes,
};

// Dio adapter. Injected Dio options provide client defaults; [config] is used
// only when creating an owned transport. Injected Dio is never closed here.
final class DioApiClient extends ApiClient {
  DioApiClient({
    this.headersProvider,
    this.onAvailabilityFailure,
    this.onAvailabilityIssue,
    NetworkConfig? config,
    Dio? dio,
    AuthenticationConfig? authentication,
    RetryConfig? retry,
    CacheConfig? cache,
    ObservabilityConfig observability = const ObservabilityConfig(),
    MonotonicClock? clock,
    this._errorMapper = const DioErrorMapper(),
  }) : _dio =
           dio ??
           createDio(config ?? (throw ArgumentError('Provide config or dio'))),
       _ownsDio = dio == null,
       _retry = retry ?? RetryConfig(),
       _observability = observability,
       _clock = clock ?? StopwatchClock() {
    if (config != null && dio != null) {
      throw ArgumentError('Provide config or dio, not both');
    }
    _cache = CacheRuntime(
      cache ?? CacheConfig(),
      Uri.parse(_dio.options.baseUrl),
      _errorMapper,
    );
    final origin = Uri.tryParse(_dio.options.baseUrl);
    _correlationOrigins =
        observability.correlation?.trustedOrigins.isNotEmpty ?? false
        ? observability.correlation!.trustedOrigins
        : origin != null && origin.host.isNotEmpty
        ? {
            Uri(
              scheme: origin.scheme,
              host: origin.host,
              port: origin.hasPort ? origin.port : null,
            ),
          }
        : const {};
    if (authentication != null) {
      if (_dio.interceptors.any(
        (interceptor) => interceptor is AuthInterceptor,
      )) {
        throw ArgumentError('Authentication is already installed on this Dio');
      }
      _authInterceptor = AuthInterceptor(
        dio: _dio,
        authentication: authentication,
      );
      _dio.interceptors.add(_authInterceptor!);
      _releaseAuthentication = _authInterceptor!.retainForClient(
        manageRegistration: true,
      );
    } else {
      final installed = _dio.interceptors.whereType<AuthInterceptor>().toList();
      if (installed.length > 1) {
        throw ArgumentError(
          'Multiple authentication interceptors on one Dio are unsupported',
        );
      }
      if (installed.isNotEmpty) {
        _authInterceptor = installed.single;
        _releaseAuthentication = _authInterceptor!.retainForClient();
      }
    }
    _installObservation();
    if (_observability.correlation != null) {
      final installed = _dio.interceptors
          .whereType<CorrelationGuardInterceptor>()
          .toList();
      final guard = installed.isEmpty
          ? CorrelationGuardInterceptor()
          : installed.single;
      if (installed.isEmpty) _dio.interceptors.add(guard);
      _releaseCorrelation = guard.retain(_dio);
    }
  }
  final Dio _dio;
  final bool _ownsDio;
  final DioErrorMapper _errorMapper;
  bool _closed = false;
  final Map<String, Object?> Function()? headersProvider;

  /// Called once after a logical request fails, after retries/offline fallback.
  /// UI callbacks are isolated so they cannot change the transport outcome.
  final void Function(String message)? onAvailabilityFailure;
  final void Function(AvailabilityFailure failure)? onAvailabilityIssue;
  AuthInterceptor? _authInterceptor;
  void Function()? _releaseAuthentication;
  int _activeRequests = 0;
  final RetryConfig _retry;
  final ObservabilityConfig _observability;
  final MonotonicClock _clock;
  late final Set<Uri> _correlationOrigins;
  void Function()? _releaseObservation;
  void Function()? _releaseCorrelation;
  final Set<_LogicalCancellation> _pending = {};
  late final CacheRuntime _cache;
  CacheController get cache => _cache.controller;

  void _inheritAuthentication() {
    if (_authInterceptor != null) return;
    final installed = _dio.interceptors.whereType<AuthInterceptor>().toList();
    if (installed.length > 1) {
      throw ArgumentError(
        'Multiple authentication interceptors on one Dio are unsupported',
      );
    }
    if (installed.isNotEmpty) {
      _authInterceptor = installed.single;
      _releaseAuthentication = _authInterceptor!.retainForClient();
    }
  }

  void _installObservation() {
    if (!_observability.enableLogging && !_observability.enableMetrics) return;
    final installed = _dio.interceptors
        .whereType<AttemptObserverInterceptor>()
        .toList();
    final tracker = installed.isEmpty
        ? AttemptObserverInterceptor()
        : installed.single;
    if (installed.isEmpty) {
      final authIndex = _dio.interceptors.indexWhere(
        (item) => item is AuthInterceptor,
      );
      _dio.interceptors.insert(authIndex < 0 ? 0 : authIndex, tracker);
    }
    _releaseObservation = tracker.retain(_dio);
  }

  @override
  Future<NetworkResponse<T>> request<T>(
    HttpMethod method,
    String url, {
    RequestConfig<T>? config,
  }) => _request(method, url, config: config);

  Future<NetworkResponse<T>> _request<T>(
    HttpMethod method,
    String url, {
    RequestConfig<T>? config,
    TransferExecution? transfer,
  }) async {
    if (_closed) throw StateError('Client is closed');
    final settings = config ?? RequestConfig<T>();
    final logical = _LogicalCancellation();
    final detach = settings.cancellation?.subscribe(logical.cancel);
    _pending.add(logical);
    _activeRequests++;
    RequestObservation? observation;
    RequestExecution? execution;
    void Function()? detachSession;
    int? status;
    Response<Object?>? streamedResponse;
    var transferReleased = false;
    void Function()? releaseTransferAdapter;
    Object? logicalFailure;
    StackTrace? logicalFailureTrace;
    try {
      // Even an injected clock can throw. The finally below owns all
      // registrations acquired at admission, including pre-dispatch failures.
      final started = _clock.elapsed;
      // Authentication is transport-wide and may have been installed after this
      // borrower was constructed. Inherit its session and registration lease.
      _inheritAuthentication();
      if (transfer?.streamResponse ?? false) {
        releaseTransferAdapter = retainResponseAdapter(_dio);
      }
      final requestAuthentication = _authInterceptor;
      final metadata =
          requestAuthentication?.prepareMetadata(settings.metadata) ??
          Map<String, Object?>.of(settings.metadata);
      final auth = requestAuthentication?.authentication.session;
      final generation = auth?.generation;
      if (auth != null && generation != null) {
        detachSession = auth.watchGeneration(generation, (reason) {
          if (!(requestAuthentication?.isSessionBound(metadata) ?? false)) {
            return;
          }
          if (reason is SessionChangedException ||
              (execution?.isWaiting ?? false) ||
              (transfer?.consuming ?? false)) {
            logical.cancel(reason);
          }
        });
      }
      if (_observability.enableLogging || _observability.enableMetrics) {
        observation = RequestObservation(
          _observability,
          _clock,
          method.name.toUpperCase(),
          started: started,
        );
        observation.log(NetworkLogKind.requestStarted);
        metadata[observationMetadataKey] = observation;
      }
      final base = _compose(
        method,
        url,
        settings,
        metadata,
        logical.token,
        streamResponse: transfer?.streamResponse == true,
      );
      _applyCorrelation(base, observation);
      if (transfer != null) {
        metadata[transferExecutionKey] = transfer;
        base.extra[transferExecutionKey] = transfer;
        if (transfer.streamResponse) base.responseType = ResponseType.stream;
      }
      final (retry, override) = _prepareReplay(
        base,
        settings.metadata,
        transfer: transfer != null,
      );
      execution = RequestExecution(
        dio: _dio,
        errorMapper: _errorMapper,
        config: retry,
        clock: _clock,
        token: logical.token,
        delayCancellation: logical.delayCancellation,
        started: started,
        settings: override,
        observation: observation,
        checkSession: () {
          final installed = _dio.interceptors.whereType<AuthInterceptor>();
          if (requestAuthentication == null
              ? installed.isNotEmpty
              : installed.length != 1 ||
                    !identical(installed.single, requestAuthentication)) {
            throw const SessionChangedException();
          }
          if (auth != null &&
              generation != null &&
              (requestAuthentication?.isSessionBound(metadata) ?? false)) {
            auth.checkGeneration(generation);
          }
        },
      );
      if (transfer != null) {
        transfer.control = TransferControl(
          logical.token,
          execution.checkActive,
        );
        execution.checkActive();
        if (transfer.prepare != null) {
          await transfer.control.wait(
            transfer.prepare!(base, transfer.control),
          );
        }
      }
      CacheOperation? cacheOperation;
      if (transfer == null && !_cache.config.enabled) {
        execution.checkActive();
        final rawCacheSettings = settings.metadata[cacheRequestSettingsKey];
        final disabledPolicy =
            (rawCacheSettings is CacheRequestSettings
                ? rawCacheSettings.policy
                : null) ??
            _cache.config.policy;
        if (disabledPolicy == CachePolicy.cacheOnly) {
          throw const CacheMissException();
        }
      }
      if (transfer == null && _cache.config.enabled) {
        var cacheAllowed =
            !isRefreshOperation &&
            override.allowReplay != false &&
            (metadata[authRequestSettingsKey] as AuthRequestSettings?)
                    ?.allowReplay !=
                false;
        var authenticated = false;
        final credentials = <String>[];
        void checkCacheActive() {
          execution!.checkActive();
          if (auth != null && generation != null) {
            auth.checkGeneration(generation);
          }
        }

        execution.checkActive();
        if (_cache.considers(base) && requestAuthentication != null) {
          final context = AuthRequestContext(
            uri: base.uri,
            method: base.method,
            headers: Map.unmodifiable(base.headers),
            metadata: Map.unmodifiable(metadata),
            body: base.data,
          );
          final authSettings = requestAuthentication
              .authentication
              .requestPolicy
              .settingsFor(context);
          cacheAllowed =
              cacheAllowed &&
              authSettings.allowReplay != false &&
              cacheAuthenticationDestinationAllowed(
                requestAuthentication,
                base,
              );
          if (authSettings.mode != AuthMode.none && cacheAllowed) {
            final snapshot = await auth!.read(expectedGeneration: generation);
            checkCacheActive();
            final tokens = snapshot.tokens;
            authenticated = tokens != null;
            if (tokens != null) {
              credentials.add(tokens.accessToken);
              if (tokens.refreshToken != null) {
                credentials.add(tokens.refreshToken!);
              }
              if (tokens.accessExpired(
                requestAuthentication.authentication.clock(),
              )) {
                cacheAllowed = false;
              }
            } else if (authSettings.mode == AuthMode.required) {
              throw const AuthenticationRequiredException();
            }
          }
        }
        cacheOperation = await _cache.prepare(
          base,
          scope: CacheScopeContext(
            sessionIdentity: auth,
            generation: generation,
            authenticated: authenticated,
          ),
          allowed: cacheAllowed,
          checkActive: checkCacheActive,
          credentials: credentials,
          correlationHeader: _observability.correlation?.headerName,
        );
      }
      final response = cacheOperation == null
          ? await execution.run(base)
          : await cacheOperation.run(() => execution!.run(base));
      if (transfer?.streamResponse ?? false) streamedResponse = response;
      status = response.statusCode;
      execution.checkActive();
      cacheOperation?.checkActive();
      await cacheOperation?.checkDelivery();
      cacheOperation?.checkActive();
      final decoder = settings.decoder;
      final T? data;
      if (transfer?.consume != null) {
        transfer!.consuming = true;
        data = await transfer.consume!(response, transfer.control) as T?;
      } else {
        data = decoder == null ? response.data as T? : decoder(response.data);
      }
      if (transfer != null) {
        await transfer.releaseResponses();
        transferReleased = true;
      }
      execution.checkActive();
      if (cacheOperation?.pending != null &&
          cacheOperation!.credentials.isNotEmpty &&
          auth != null) {
        final latest = await auth.read(expectedGeneration: generation);
        if (latest.tokens != null) {
          cacheOperation.credentials.add(latest.tokens!.accessToken);
          if (latest.tokens!.refreshToken != null) {
            cacheOperation.credentials.add(latest.tokens!.refreshToken!);
          }
        }
      }
      await cacheOperation?.commit();
      execution.checkActive();
      cacheOperation?.checkActive();
      _recordOutcome(observation, status);
      return NetworkResponse(
        data: data,
        statusCode: status,
        headers: response.headers.map,
        requestUrl: response.requestOptions.uri,
        statusMessage: response.statusMessage,
        cache: cacheOperation?.info,
      );
    } catch (error, trace) {
      final availability = NetworkAvailability.failureFor(error);
      if (!logical.token.isCancelled && availability != null) {
        try {
          onAvailabilityIssue?.call(availability);
          onAvailabilityFailure?.call(availability.message);
        } catch (_) {
          // Presentation callbacks must not replace the original failure.
        }
      }
      logicalFailure = error;
      logicalFailureTrace = trace;
      final cancelled =
          logical.token.isCancelled || error is RequestCancelledException;
      if (error is NetworkException) status = error.statusCode ?? status;
      _recordOutcome(observation, status, error: error, cancelled: cancelled);
      Error.throwWithStackTrace(error, trace);
    } finally {
      try {
        if (transfer != null && !transferReleased) {
          try {
            await transfer.releaseResponses();
          } catch (cleanup) {
            throw TransferCleanupException(
              primaryFailure: logicalFailure,
              cleanupFailures: [cleanup],
              trace: logicalFailureTrace,
            );
          }
        }
        if (streamedResponse?.data is ResponseBody &&
            !(transfer?.consuming ?? false)) {
          await (streamedResponse!.data as ResponseBody).stream
              .listen(null)
              .cancel();
        }
      } finally {
        releaseTransferAdapter?.call();
        detachSession?.call();
        detach?.call();
        _pending.remove(logical);
        _activeRequests--;
        if (_closed && _activeRequests == 0) _removeAuthentication();
      }
    }
  }

  @override
  void close({bool force = false}) {
    if (_closed) return;
    _closed = true;
    _cache.close();
    if (_ownsDio) {
      for (final logical in List<_LogicalCancellation>.of(_pending)) {
        logical.cancel();
      }
      _dio.close(force: force);
    }
    if (_activeRequests == 0) _removeAuthentication();
  }

  void _removeAuthentication() {
    _cache.release();
    _releaseAuthentication?.call();
    _releaseAuthentication = null;
    _authInterceptor = null;
    _releaseObservation?.call();
    _releaseObservation = null;
    _releaseCorrelation?.call();
    _releaseCorrelation = null;
  }
}

final class _LogicalCancellation {
  final token = CancelToken();
  final delayCancellation = RequestCancellation();
  void cancel([Object? reason]) {
    token.cancel(reason);
    delayCancellation.cancel();
  }
}
