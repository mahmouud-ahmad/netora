import 'dart:async';

import 'package:dio/dio.dart';

import '../errors.dart';
import 'contracts.dart';

const _refreshOperationKey = Object();

// Internal guard: general client retry is disabled for refresh-handler requests
// unless that request explicitly supplies its own enabled RetryConfig.
bool get isRefreshOperation => Zone.current[_refreshOperationKey] != null;

// Snapshot identity includes the login/logout generation, never printable tokens.
final class SessionSnapshot {
  const SessionSnapshot(this.generation, this.tokens);
  final int generation;
  final TokenPair? tokens;
  @override
  String toString() => 'SessionSnapshot(generation: $generation)';
}

// Serializes storage and fences refresh results across login/logout. All runtime
// token mutations must go through this object, not directly through the provider.
final class AuthSession {
  AuthSession({required this.tokenProvider, this.sessionHandler});
  final TokenProvider tokenProvider;
  final SessionHandler? sessionHandler;
  int _generation = 0;
  bool _invalidated = false;
  Future<void> _tail = Future<void>.value();
  final Set<void Function(AuthenticationException)> _generationObservers = {};
  int get generation => _generation;

  // Observe invalidation until detached. Callbacks run synchronously and must
  // not throw. Used to cancel requests during the final pre-dispatch gap.
  void Function() watchGeneration(
    int expected,
    void Function(AuthenticationException) onChanged,
  ) {
    if (expected != _generation) {
      onChanged(const SessionChangedException());
    } else {
      _generationObservers.add(onChanged);
    }
    return () => _generationObservers.remove(onChanged);
  }

  int _advanceGeneration() {
    final advanced = ++_generation;
    _invalidated = true;
    return advanced;
  }

  void _notifyGeneration(AuthenticationException reason) {
    final observers = List<void Function(AuthenticationException)>.of(
      _generationObservers,
    );
    _generationObservers.clear();
    Object? failure;
    StackTrace? failureTrace;
    for (final observer in observers) {
      try {
        observer(reason);
      } catch (error, trace) {
        failure ??= error;
        failureTrace ??= trace;
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, failureTrace!);
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<T> _storage<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (error, trace) {
      Error.throwWithStackTrace(
        TokenStorageException(cause: error, stackTrace: trace),
        trace,
      );
    }
  }

  void checkGeneration(int expected) {
    if (expected != _generation) throw const SessionChangedException();
  }

  Future<SessionSnapshot> read({int? expectedGeneration}) =>
      _serialized(() async {
        final expected = expectedGeneration ?? _generation;
        checkGeneration(expected);
        final tokens = _invalidated
            ? null
            : await _storage(tokenProvider.readTokens);
        checkGeneration(expected);
        return SessionSnapshot(expected, tokens);
      });

  // Replace a session after login; immediately invalidates old in-flight work.
  Future<void> replaceTokens(TokenPair tokens) {
    final expected = _advanceGeneration();
    final operation = _serialized(() async {
      checkGeneration(expected);
      await _storage(() => tokenProvider.saveTokens(tokens));
      checkGeneration(expected);
      _invalidated = false;
    });
    // Reserve storage order before invoking potentially reentrant observers.
    _notifyGeneration(const SessionChangedException());
    return operation;
  }

  // Logout invalidates memory immediately, even if persistent clearing fails.
  Future<void> logout() => _end(_generation, SessionEndReason.logout);

  Future<void> expire(int expectedGeneration, SessionEndReason reason) =>
      _end(expectedGeneration, reason);
  Future<void> _end(int expected, SessionEndReason reason) {
    if (expected != _generation) return Future<void>.value();
    final endedGeneration = _advanceGeneration();
    final operation =
        _serialized(() async {
          // A newer login queued after this operation will persist its own tokens.
          await _storage(tokenProvider.clearTokens);
        }).then((_) async {
          if (endedGeneration == _generation && sessionHandler != null) {
            try {
              await sessionHandler!.onSessionEnded(reason);
            } catch (error, trace) {
              Error.throwWithStackTrace(
                SessionNotificationException(cause: error, stackTrace: trace),
                trace,
              );
            }
          }
        });
    _notifyGeneration(switch (reason) {
      SessionEndReason.logout => const SessionChangedException(),
      SessionEndReason.refreshRejected => const RefreshRejectedException(),
      SessionEndReason.missingRefreshToken =>
        const MissingRefreshTokenException(),
      SessionEndReason.invalidCredentials =>
        const AuthenticationRequiredException(),
    });
    return operation;
  }

  Future<SessionSnapshot> commitRefresh(
    SessionSnapshot original,
    TokenPair tokens,
  ) => _serialized(() async {
    checkGeneration(original.generation);
    final current = _invalidated
        ? null
        : await _storage(tokenProvider.readTokens);
    checkGeneration(original.generation);
    if (!_sameTokens(current, original.tokens)) {
      return SessionSnapshot(original.generation, current);
    }
    await _storage(() => tokenProvider.saveTokens(tokens));
    checkGeneration(original.generation);
    return SessionSnapshot(original.generation, tokens);
  });
}

bool _sameTokens(TokenPair? a, TokenPair? b) =>
    a?.accessToken == b?.accessToken &&
    a?.refreshToken == b?.refreshToken &&
    a?.accessTokenExpiresAt == b?.accessTokenExpiresAt &&
    a?.refreshTokenExpiresAt == b?.refreshTokenExpiresAt;

// One refresh future per session generation, shared by all waiters.
final class RefreshCoordinator {
  RefreshCoordinator({
    required this.session,
    required this.refreshHandler,
    this.failurePolicy = const DefaultAuthFailurePolicy(),
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;
  final AuthSession session;
  final TokenRefreshHandler refreshHandler;
  final AuthFailurePolicy failurePolicy;
  final DateTime Function() clock;
  Future<SessionSnapshot>? _flight;
  int? _flightGeneration;
  Future<SessionSnapshot>? _endedFlight;
  int? _endedGeneration;

  Future<SessionSnapshot> refresh(SessionSnapshot failed) {
    final ancestors =
        Zone.current[_refreshOperationKey] as Set<RefreshCoordinator>?;
    if (ancestors?.contains(this) ?? false) {
      // A handler must not join a flight whose completion depends on that handler.
      return Future<SessionSnapshot>.error(const TokenRefreshException());
    }
    if (_endedGeneration == failed.generation) return _endedFlight!;
    if (_flight != null && _flightGeneration == failed.generation) {
      return _flight!;
    }
    final future = _run(failed);
    _flight = future;
    _flightGeneration = failed.generation;
    // Observe failures even when every waiting request is cancelled.
    future.then<void>(
      (_) {
        if (identical(_flight, future)) _flight = null;
      },
      onError: (Object _, StackTrace _) {
        if (session.generation != failed.generation &&
            (_endedGeneration == null ||
                failed.generation >= _endedGeneration!)) {
          _endedGeneration = failed.generation;
          _endedFlight = future;
        }
        if (identical(_flight, future)) _flight = null;
      },
    );
    return future;
  }

  Future<SessionSnapshot> _run(SessionSnapshot failed) async {
    try {
      final current = await session.read(expectedGeneration: failed.generation);
      if (!_sameTokens(current.tokens, failed.tokens)) return current;
      final tokens = current.tokens;
      if (tokens == null ||
          tokens.refreshToken == null ||
          tokens.refreshExpired(clock())) {
        throw const MissingRefreshTokenException();
      }
      final updated = await runZoned(
        () => refreshHandler.refresh(tokens),
        zoneValues: {
          _refreshOperationKey: Set<RefreshCoordinator>.unmodifiable({
            ...?Zone.current[_refreshOperationKey] as Set<RefreshCoordinator>?,
            this,
          }),
        },
      );
      session.checkGeneration(failed.generation);
      if (updated.accessExpired(clock())) throw const TokenRefreshException();
      return await session.commitRefresh(current, updated);
    } catch (error, trace) {
      if (error is SessionChangedException || error is TokenStorageException) {
        rethrow;
      }
      if (error is RequestCancelledException) rethrow;
      if (error is DioException && error.type == DioExceptionType.cancel) {
        Error.throwWithStackTrace(
          const DioErrorMapper().map(error, trace),
          trace,
        );
      }
      // Handler transports may use raw Dio; status classification stays in the
      // interceptor's default adapter policy or a consumer-supplied policy.
      final reason = failurePolicy.expirationReason(error);
      if (reason != null) await session.expire(failed.generation, reason);
      if (error is AuthenticationException) rethrow;
      if (reason == SessionEndReason.refreshRejected) {
        Error.throwWithStackTrace(
          RefreshRejectedException(cause: error, stackTrace: trace),
          trace,
        );
      }
      Error.throwWithStackTrace(
        TokenRefreshException(cause: error, stackTrace: trace),
        trace,
      );
    }
  }
}
