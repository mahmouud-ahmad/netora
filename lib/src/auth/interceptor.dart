import 'dart:async';

import 'package:dio/dio.dart';

import '../errors.dart';
import '../replay.dart';
import '../transfer/execution.dart';

import 'contracts.dart';
import 'session.dart';

// Internal cache admission uses the same transport-wide origin policy.
bool cacheAuthenticationDestinationAllowed(
  AuthInterceptor interceptor,
  RequestOptions request,
) =>
    interceptor._trusted(interceptor._context(request)) &&
    interceptor.authentication.redirectControlSupported;

// Optional authentication composition. Reuse one config to share a coordinator
// across transports for the same session. Origins use exact scheme/host/port.
final class AuthenticationConfig {
  AuthenticationConfig({
    required this.session,
    TokenRefreshHandler? refreshHandler,
    Iterable<Uri> trustedOrigins = const [],
    this.requestPolicy = const DefaultAuthRequestPolicy(),
    AuthFailurePolicy failurePolicy = const DefaultAuthFailurePolicy(),
    this.authorizationScheme = 'Bearer',
    this.allowInsecureHttp = false,
    this.redirectControlSupported = !const bool.fromEnvironment(
      'dart.library.js_interop',
    ),
    DateTime Function()? clock,
  }) : trustedOrigins = Set.unmodifiable(trustedOrigins),
       clock = clock ?? DateTime.now,
       coordinator = refreshHandler == null
           ? null
           : RefreshCoordinator(
               session: session,
               refreshHandler: refreshHandler,
               failurePolicy: failurePolicy,
               clock: clock,
             ) {
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9_-]*$').hasMatch(authorizationScheme)) {
      throw ArgumentError('Invalid authorization scheme');
    }
    for (final uri in this.trustedOrigins) {
      if (!['https', 'http'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment ||
          (uri.path.isNotEmpty && uri.path != '/')) {
        throw ArgumentError(
          'Trusted origins must be HTTP(S) origins without credentials or paths',
        );
      }
    }
  }
  final AuthSession session;
  final Set<Uri> trustedOrigins;
  final AuthRequestPolicy requestPolicy;
  final String authorizationScheme;
  final bool allowInsecureHttp;

  // Must only be enabled for an adapter that honors followRedirects=false.
  // Browser XHR cannot enforce this and is rejected by default.
  final bool redirectControlSupported;
  final DateTime Function() clock;
  final RefreshCoordinator? coordinator;
}

final class _RequestState {
  _RequestState(this.generation, {this.replayed = false});
  final int generation;
  final bool replayed;
  SessionSnapshot? snapshot;
  bool injected = false;
  bool awaitingRefresh = false;
  bool replayableBody = false;
  Object? bodySnapshot;
  void Function()? detachGeneration;
  AuthRequestSettings settings = const AuthRequestSettings();
  _SessionStamp? stamp;
  bool _consumed = false;
  bool get authReplayUsed =>
      replayed || _consumed || (stamp?.replayUsed ?? false);
  void consumeReplay() {
    _consumed = true;
    if (stamp != null) stamp!.replayUsed = true;
  }
}

final class _SessionStamp {
  _SessionStamp(this.session, this.generation);
  final AuthSession session;
  final int generation;
  bool replayUsed = false;
  bool sessionBound = false;
  @override
  String toString() => 'AuthenticationSessionStamp(generation: $generation)';
}

// Install once on a dedicated Dio, after interceptors that modify destination
// or credentials. Uses weak private state rather than putting tokens in extra.
final class AuthInterceptor extends Interceptor {
  AuthInterceptor({required this.dio, required this.authentication})
    : _origins = authentication.trustedOrigins.isNotEmpty
          ? authentication.trustedOrigins
          : _baseOrigin(dio.options.baseUrl);
  final Dio dio;
  final AuthenticationConfig authentication;
  final Expando<_RequestState> _states = Expando<_RequestState>();
  final Set<Uri> _origins;
  int _clientReferences = 0;
  bool _clientManaged = false;

  // Retain transport authentication for a DioApiClient borrower. The returned
  // idempotent release removes constructor-installed auth only at the last lease.
  // Manually installed interceptors stay owned by the consuming application.
  void Function() retainForClient({bool manageRegistration = false}) {
    _clientReferences++;
    _clientManaged = _clientManaged || manageRegistration;
    var released = false;
    return () {
      if (released) return;
      released = true;
      _clientReferences--;
      if (_clientReferences == 0 && _clientManaged) {
        dio.interceptors.remove(this);
      }
    };
  }

  void _releaseRequest(RequestOptions options) {
    final state = _states[options];
    state?.detachGeneration?.call();
    if (state != null) state.detachGeneration = null;
  }

  // Capture the session synchronously before Dio queues interceptors. Used by
  // DioApiClient; direct Dio consumers can pass this as Options.extra.
  Map<String, Object?> prepareMetadata(Map<String, Object?> metadata) => {
    ...metadata,
    'reusable_network.auth.session': _SessionStamp(
      authentication.session,
      authentication.session.generation,
    ),
  };

  // True after the auth policy binds a prepared logical stamp to this session.
  // Public exclusions remain independent of login/logout and retry backoff.
  bool isSessionBound(Map<String, Object?> metadata) {
    final stamp = metadata['reusable_network.auth.session'];
    return stamp is _SessionStamp &&
        identical(stamp.session, authentication.session) &&
        stamp.sessionBound;
  }

  AuthRequestContext _context(RequestOptions o) => AuthRequestContext(
    uri: o.uri,
    method: o.method,
    headers: Map<String, Object?>.unmodifiable(o.headers),
    metadata: Map<String, Object?>.unmodifiable(o.extra),
    body: o.data,
  );
  static Set<Uri> _baseOrigin(String baseUrl) {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null || uri.host.isEmpty) return const {};
    return {
      Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
      ),
    };
  }

  bool _trusted(AuthRequestContext context) =>
      authentication.requestPolicy.mayAttachCredentials(context, _origins) &&
      (context.uri.scheme == 'https' ||
          authentication.allowInsecureHttp && context.uri.scheme == 'http') &&
      context.uri.userInfo.isEmpty;
  bool _hasHeader(RequestOptions o, String name) =>
      o.headers.keys.any((k) => k.toLowerCase() == name);
  void _removeAuthorization(RequestOptions o) {
    // Rebuild rather than delete/reinsert in Dio's custom-equality header map.
    o.headers = <String, Object?>{
      for (final entry in o.headers.entries)
        if (entry.key.toLowerCase() != 'authorization') entry.key: entry.value,
    };
  }

  void _protectCredentials(RequestOptions o) {
    if (_hasHeader(o, 'authorization') || _hasHeader(o, 'cookie')) {
      if (!_trusted(_context(o)) || !authentication.redirectControlSupported) {
        throw const AuthenticationDestinationException();
      }
      o.followRedirects = false;
    }
  }

  Future<T> _wait<T>(Future<T> work, RequestOptions o) {
    final token = o.cancelToken;
    if (token == null) return work;
    if (token.isCancelled) {
      // Attach an observer before abandoning storage/refresh work.
      work.then<void>((_) {}, onError: (Object _, StackTrace _) {});
      return Future<T>.error(token.cancelError!);
    }
    return Future.any<T>([
      work,
      token.whenCancel.then<T>((error) => throw error),
    ]);
  }

  DioException _failure(Object failure, StackTrace trace, RequestOptions o) =>
      failure is DioException
      ? failure
      : failure is Error
      ? authenticationProgrammingFailure(failure, trace, o)
      : DioException(
          requestOptions: o,
          error: failure,
          stackTrace: trace,
          message: 'Authentication operation failed',
        );

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      final context = _context(options);
      if (context.uri.userInfo.isNotEmpty) {
        throw const AuthenticationDestinationException();
      }
      final settings = authentication.requestPolicy.settingsFor(context);
      final stamp = options.extra['reusable_network.auth.session'];
      final generation =
          stamp is _SessionStamp &&
              identical(stamp.session, authentication.session)
          ? stamp.generation
          : authentication.session.generation;
      final state = _states[options] ?? _RequestState(generation);
      if (stamp is _SessionStamp) state.stamp = stamp;
      if (stamp is _SessionStamp) {
        stamp.sessionBound = settings.mode != AuthMode.none;
      }
      _states[options] = state;
      state.settings = settings;
      if (settings.mode == AuthMode.none) {
        _protectCredentials(options);
        handler.next(options);
        return;
      }
      authentication.session.checkGeneration(state.generation);
      if (!_trusted(context)) {
        if (settings.mode == AuthMode.required ||
            _hasHeader(options, 'authorization') ||
            _hasHeader(options, 'cookie')) {
          throw const AuthenticationDestinationException();
        }
        handler.next(options);
        return;
      }
      options.cancelToken ??= CancelToken();
      state.detachGeneration ??= authentication.session.watchGeneration(
        state.generation,
        (reason) {
          // Refresh waiters observe the coordinated expiry only after clearing
          // storage and notifying the session handler have completed.
          if (state.awaitingRefresh && reason is! SessionChangedException) {
            return;
          }
          options.cancelToken!.cancel(reason);
        },
      );
      if (_hasHeader(options, 'authorization') &&
          !settings.overwriteAuthorization &&
          !state.replayed) {
        _protectCredentials(options);
        handler.next(options);
        return;
      }
      var snapshot = await _wait(
        authentication.session.read(expectedGeneration: state.generation),
        options,
      );
      var tokens = snapshot.tokens;
      if (tokens != null && tokens.accessExpired(authentication.clock())) {
        if (settings.allowRefresh &&
            authentication.coordinator != null &&
            !state.authReplayUsed) {
          state.consumeReplay();
          state.awaitingRefresh = true;
          snapshot = await _wait(
            authentication.coordinator!.refresh(snapshot),
            options,
          );
          state.awaitingRefresh = false;
          tokens = snapshot.tokens;
        } else {
          tokens = null;
        }
      }
      authentication.session.checkGeneration(state.generation);
      if (options.cancelToken?.isCancelled ?? false) {
        throw options.cancelToken!.cancelError!;
      }
      if (tokens == null) {
        if (settings.mode == AuthMode.required) {
          throw const AuthenticationRequiredException();
        }
      } else {
        _removeAuthorization(options);
        options.headers['Authorization'] =
            '${authentication.authorizationScheme} ${tokens.accessToken}';
        state.snapshot = snapshot;
        state.injected = true;
        final transfer = options.extra[transferExecutionKey];
        state.replayableBody = transfer is TransferExecution
            ? transfer.replayable
            : isReplayableBody(options.data);
        if (state.replayableBody && transfer is! TransferExecution) {
          state.bodySnapshot = snapshotBody(options.data);
          options.data = state.bodySnapshot;
        }
      }
      _protectCredentials(options);
      handler.next(options);
    } catch (error, trace) {
      _releaseRequest(options);
      handler.reject(_failure(error, trace, options));
    }
  }

  @override
  void onResponse(
    Response<Object?> response,
    ResponseInterceptorHandler handler,
  ) {
    _releaseRequest(response.requestOptions);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final error = err;
    final options = error.requestOptions;
    final state = _states[options];
    final coordinator = authentication.coordinator;
    try {
      if (error.type != DioExceptionType.badResponse ||
          error.response?.statusCode != 401 ||
          state == null ||
          !state.injected ||
          state.authReplayUsed ||
          !state.settings.allowRefresh ||
          !state.replayableBody ||
          coordinator == null ||
          !authentication.requestPolicy.mayReplay(
            _context(options),
            state.settings,
          ) ||
          !(options.extra[transferExecutionKey] is TransferExecution
              ? (options.extra[transferExecutionKey] as TransferExecution)
                    .replayable
              : isReplayableBody(options.data))) {
        handler.next(error);
        _releaseRequest(options);
        return;
      }
      state.awaitingRefresh = true;
      state.consumeReplay();
      final snapshot = await _wait(
        coordinator.refresh(state.snapshot!),
        options,
      );
      state.awaitingRefresh = false;
      authentication.session.checkGeneration(state.generation);
      if (snapshot.tokens == null) {
        throw const AuthenticationRequiredException();
      }
      if (options.cancelToken?.isCancelled ?? false) {
        throw options.cancelToken!.cancelError!;
      }
      final replay = options.copyWith(
        headers: Map<String, Object?>.of(options.headers),
        extra: Map<String, Object?>.of(options.extra),
      );
      replay.data = state.bodySnapshot;
      final transfer = options.extra[transferExecutionKey];
      if (transfer is TransferExecution && transfer.buildBody != null) {
        replay.data = await transfer.control.wait(
          transfer.buildBody!(transfer.control),
        );
        transfer.control.check();
      }
      _removeAuthorization(replay);
      _states[replay] = _RequestState(state.generation, replayed: true);
      final response = await fetchAttempt(dio, replay);
      handler.resolve(response);
    } catch (failure, trace) {
      handler.reject(_failure(failure, trace, options));
    } finally {
      _releaseRequest(options);
    }
  }
}
