import '../errors.dart';

import 'package:dio/dio.dart';

// Immutable, opaque credentials. No JWT parsing or implicit persistence.
final class TokenPair {
  TokenPair({
    required this.accessToken,
    this.refreshToken,
    this.accessTokenExpiresAt,
    this.refreshTokenExpiresAt,
  }) {
    if (accessToken.trim().isEmpty ||
        accessToken.contains(RegExp(r'[\r\n]')) ||
        (refreshToken != null && refreshToken!.trim().isEmpty)) {
      throw ArgumentError('Tokens must be nonempty and safe for headers');
    }
  }
  final String accessToken;
  final String? refreshToken;
  final DateTime? accessTokenExpiresAt;
  final DateTime? refreshTokenExpiresAt;
  bool accessExpired(DateTime now) =>
      accessTokenExpiresAt != null && !now.isBefore(accessTokenExpiresAt!);
  bool refreshExpired(DateTime now) =>
      refreshTokenExpiresAt != null && !now.isBefore(refreshTokenExpiresAt!);
  @override
  String toString() => 'TokenPair(redacted)';
  Map<String, Object?> toDiagnostics() => {
    'hasRefreshToken': refreshToken != null,
    'hasAccessExpiry': accessTokenExpiresAt != null,
    'hasRefreshExpiry': refreshTokenExpiresAt != null,
  };
}

// Implement with consumer-owned secure storage. Operations must be atomic.
abstract interface class TokenProvider {
  Future<TokenPair?> readTokens();
  Future<void> saveTokens(TokenPair tokens);
  Future<void> clearTokens();
}

// Consumer-defined refresh transport and parsing. Use a separate unauthenticated
// client or AuthRequestSettings(mode: AuthMode.none) to prevent recursion.
abstract interface class TokenRefreshHandler {
  Future<TokenPair> refresh(TokenPair currentTokens);
}

enum AuthMode { required, optional, none }

// Stable metadata key for [AuthRequestSettings], with no Dio dependency.
const authRequestSettingsKey = 'reusable_network.auth.settings';

// Per-request settings. Replay opt-in never makes streams/multipart reusable.
final class AuthRequestSettings {
  const AuthRequestSettings({
    this.mode = AuthMode.optional,
    this.allowRefresh = true,
    this.allowReplay,
    this.overwriteAuthorization = false,
  });
  final AuthMode mode;
  final bool allowRefresh;
  final bool? allowReplay;
  final bool overwriteAuthorization;
}

// Transport-independent policy input. Raw body/headers are not diagnostics.
final class AuthRequestContext {
  const AuthRequestContext({
    required this.uri,
    required this.method,
    required this.headers,
    required this.metadata,
    this.body,
  });
  final Uri uri;
  final String method;
  final Map<String, Object?> headers;
  final Map<String, Object?> metadata;
  final Object? body;
  @override
  String toString() => 'AuthRequestContext(redacted)';
}

// Override endpoint exclusions and replay decisions without substring matching.
abstract class AuthRequestPolicy {
  const AuthRequestPolicy();
  AuthRequestSettings settingsFor(AuthRequestContext request) =>
      request.metadata[authRequestSettingsKey] as AuthRequestSettings? ??
      const AuthRequestSettings();
  bool mayAttachCredentials(
    AuthRequestContext request,
    Set<Uri> trustedOrigins,
  ) =>
      trustedOrigins.any(
        (origin) =>
            origin.scheme == request.uri.scheme &&
            origin.host == request.uri.host &&
            origin.port == request.uri.port,
      ) &&
      request.uri.userInfo.isEmpty;
  bool mayReplay(AuthRequestContext request, AuthRequestSettings settings) =>
      settings.allowReplay ??
      ['GET', 'HEAD'].contains(request.method.toUpperCase());
}

final class DefaultAuthRequestPolicy extends AuthRequestPolicy {
  const DefaultAuthRequestPolicy();
}

enum SessionEndReason {
  refreshRejected,
  missingRefreshToken,
  invalidCredentials,
  logout,
}

// Callback target, independent of navigation and UI. Never receives credentials.
abstract interface class SessionHandler {
  Future<void> onSessionEnded(SessionEndReason reason);
}

// Only definitive rejections expire sessions by default. Temporary failures
// retain tokens. Backend-specific classification belongs to consumers.
abstract class AuthFailurePolicy {
  const AuthFailurePolicy();
  SessionEndReason? expirationReason(Object failure) =>
      failure is RefreshRejectedException
      ? SessionEndReason.refreshRejected
      : null;
}

final class DefaultAuthFailurePolicy extends AuthFailurePolicy {
  const DefaultAuthFailurePolicy({this.expireWithoutRefreshToken = false});
  final bool expireWithoutRefreshToken;
  @override
  SessionEndReason? expirationReason(Object failure) {
    if (failure is RefreshRejectedException ||
        failure is UnauthorizedException ||
        failure is ForbiddenException ||
        failure is DioException &&
            failure.type == DioExceptionType.badResponse &&
            [401, 403].contains(failure.response?.statusCode)) {
      return SessionEndReason.refreshRejected;
    }
    if (expireWithoutRefreshToken && failure is MissingRefreshTokenException) {
      return SessionEndReason.missingRefreshToken;
    }
    return null;
  }
}

// Safe authentication failure; raw causes are for explicit inspection only.
class AuthenticationException extends NetworkException {
  const AuthenticationException(super.message, {super.cause, super.stackTrace});
}

final class AuthenticationRequiredException extends AuthenticationException {
  const AuthenticationRequiredException() : super('Authentication is required');
}

final class AuthenticationDestinationException extends AuthenticationException {
  const AuthenticationDestinationException()
    : super('Credentials cannot be sent to this destination or adapter');
}

final class SessionChangedException extends AuthenticationException {
  const SessionChangedException() : super('Authentication session changed');
}

final class MissingRefreshTokenException extends AuthenticationException {
  const MissingRefreshTokenException()
    : super('No usable refresh token is available');
}

final class RefreshRejectedException extends AuthenticationException {
  const RefreshRejectedException({super.cause, super.stackTrace})
    : super('Refresh credentials were rejected');
}

final class TokenStorageException extends AuthenticationException {
  const TokenStorageException({super.cause, super.stackTrace})
    : super('Token storage operation failed');
}

final class TokenRefreshException extends AuthenticationException {
  const TokenRefreshException({super.cause, super.stackTrace})
    : super('Token refresh failed');
}

final class SessionNotificationException extends AuthenticationException {
  const SessionNotificationException({super.cause, super.stackTrace})
    : super('Session notification failed');
}
