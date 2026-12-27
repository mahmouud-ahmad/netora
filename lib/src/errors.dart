import 'package:dio/dio.dart';

enum AvailabilityFailure {
  serverUnavailable(NetworkAvailability.serverUnavailable),
  unreachable(NetworkAvailability.unreachable),
  timedOut(NetworkAvailability.timedOut);

  const AvailabilityFailure(this.message);
  final String message;
}

/// Safe English availability messages, independent of backend error bodies.
/// A transport failure cannot prove whether the device or server is offline.
abstract final class NetworkAvailability {
  static const serverUnavailable =
      'The server is currently unavailable. Please try again later.';
  static const unreachable =
      'Unable to reach the server. Please check your internet connection and try again later.';
  static const timedOut =
      'The server is taking too long to respond. Please try again later.';

  static String? messageFor(Object? error) => failureFor(error)?.message;

  static AvailabilityFailure? failureFor(Object? error) {
    if (error is! NetworkException) return null;
    final status = error.statusCode;
    if (error is ServerException ||
        (status != null && status >= 500 && status <= 599)) {
      return AvailabilityFailure.serverUnavailable;
    }
    if (error is ConnectionException) return AvailabilityFailure.unreachable;
    if (error is ConnectionTimeoutException ||
        error is SendTimeoutException ||
        error is ReceiveTimeoutException) {
      return AvailabilityFailure.timedOut;
    }
    return null;
  }
}

final class _AuthenticationProgrammingFailure {
  const _AuthenticationProgrammingFailure(this.error, this.trace);
  final Error error;
  final StackTrace trace;
}

// Internal bridge for interceptor callback programming failures.
DioException authenticationProgrammingFailure(
  Error error,
  StackTrace trace,
  RequestOptions options,
) => DioException(
  requestOptions: options,
  error: _AuthenticationProgrammingFailure(error, trace),
  stackTrace: trace,
  message: 'Authentication policy failed',
);

bool _sensitiveKey(String key) =>
    RegExp(r'authorization|cookie|token|password|secret|apikey|credential')
        .hasMatch(key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), ''));

// Redact known request secrets and credential fields without assuming an envelope.
ParsedError _redactParsedError(ParsedError parsed, DioException error) {
  final secrets = <String>{};
  void collect(Object? value) {
    if (value is String && value.isNotEmpty) secrets.add(value);
    if (value is Map<Object?, Object?>) {
      for (final item in value.values) {
        collect(item);
      }
    } else if (value is Iterable<Object?>) {
      for (final item in value) {
        collect(item);
      }
    }
  }

  void collectFields(Object? value) {
    if (value is Map<Object?, Object?>) {
      for (final entry in value.entries) {
        if (entry.key is String && _sensitiveKey(entry.key as String)) {
          collect(entry.value);
        } else {
          collectFields(entry.value);
        }
      }
    } else if (value is Iterable<Object?>) {
      for (final item in value) {
        collectFields(item);
      }
    }
  }

  final uri = error.requestOptions.uri;
  for (final component in uri.userInfo.split(':')) {
    collect(component);
  }
  for (final values in uri.queryParametersAll.values) {
    collect(values);
  }
  for (final entry in error.requestOptions.headers.entries) {
    if (_sensitiveKey(entry.key)) {
      collect(entry.value);
      if (entry.value is String) {
        // Also redact the token without its Bearer prefix or cookie name.
        for (final part in (entry.value as String).split(RegExp(r'[\s;=]+'))) {
          if (!['Bearer', 'Basic'].contains(part)) collect(part);
        }
      }
    }
  }
  collectFields(error.requestOptions.data);
  collectFields(error.response?.data);
  collectFields(error.response?.headers.map);
  collectFields(parsed.details);
  final ordered = secrets.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  String redactText(String text) {
    for (final secret in ordered) {
      text = text.replaceAll(secret, '[REDACTED]');
    }
    return text;
  }

  Object? redact(Object? value) {
    if (value is String) return redactText(value);
    if (value is Map<Object?, Object?>) {
      return Map<Object?, Object?>.unmodifiable(
        value.map(
          (key, item) => MapEntry(
            key is String ? redactText(key) : key,
            key is String && _sensitiveKey(key) ? '[REDACTED]' : redact(item),
          ),
        ),
      );
    }
    if (value is Iterable<Object?>) {
      return List<Object?>.unmodifiable(value.map(redact));
    }
    return value;
  }

  return ParsedError(
    message: parsed.message == null ? null : redactText(parsed.message!),
    details: redact(parsed.details),
  );
}

// Safe parsed backend details. Custom parsers must redact sensitive values.
final class ParsedError {
  const ParsedError({this.message, this.details});
  final String? message;
  final Object? details;
}

// Optional backend-specific parsing. Parser failures propagate unchanged.
abstract interface class ErrorResponseParser {
  ParsedError parse(Object? body, int? statusCode);
}

// Base failure. Context excludes query, fragment, headers and request bodies.
// The original cause is retained for explicit diagnostics, never in toString.
class NetworkException implements Exception {
  const NetworkException(
    this.message, {
    this.statusCode,
    this.cause,
    this.requestUrl,
    this.details,
    this.stackTrace,
  });
  final String message;
  final int? statusCode;
  final Object? cause;
  final Uri? requestUrl;
  final Object? details;
  final StackTrace? stackTrace;

  // Safe serialization for logs: excludes message, cause, details and URL path.
  // Raw diagnostic fields remain available for explicit, controlled inspection.
  Map<String, Object?> toDiagnostics() => {
    'type': runtimeType.toString(),
    'statusCode': statusCode,
  };
  @override
  String toString() => statusCode == null
      ? runtimeType.toString()
      : '$runtimeType (HTTP $statusCode)';
}

// Redacts credentials, query and fragment from diagnostic URLs.
Uri safeRequestUrl(Uri uri) => Uri(
  scheme: uri.scheme,
  host: uri.host,
  port: uri.hasPort ? uri.port : null,
  path: uri.path,
);

// Maps Dio failures with optional backend parsing and explicit validation policy.
final class DioErrorMapper {
  const DioErrorMapper({this.parser, this.validationStatuses = const {422}});
  final ErrorResponseParser? parser;
  final Set<int> validationStatuses;

  NetworkException map(DioException error, StackTrace trace) {
    if (error.error case _AuthenticationProgrammingFailure(
      error: final failure,
      trace: final failureTrace,
    )) {
      Error.throwWithStackTrace(failure, failureTrace);
    }
    // Authentication interceptors preserve package failures inside Dio wrappers.
    if (error.error is NetworkException) return error.error as NetworkException;
    final status = error.response?.statusCode;
    final rawParsed = error.type == DioExceptionType.badResponse
        ? parser?.parse(error.response?.data, status)
        : null;
    final parsed = rawParsed == null
        ? null
        : _redactParsedError(rawParsed, error);
    final message =
        (error.type == DioExceptionType.badResponse &&
                status != null &&
                status >= 500 &&
                status <= 599
            ? NetworkAvailability.serverUnavailable
            : null) ??
        parsed?.message ??
        switch (error.type) {
          DioExceptionType.connectionTimeout => NetworkAvailability.timedOut,
          DioExceptionType.sendTimeout => NetworkAvailability.timedOut,
          DioExceptionType.receiveTimeout => NetworkAvailability.timedOut,
          DioExceptionType.connectionError => NetworkAvailability.unreachable,
          DioExceptionType.badCertificate =>
            'TLS certificate validation failed',
          DioExceptionType.cancel => 'Request cancelled',
          DioExceptionType.badResponse => 'HTTP request rejected',
          DioExceptionType.unknown => 'Unexpected transport failure',
          DioExceptionType.transformTimeout =>
            'Response transformation timed out',
        };
    final context = ExceptionContext(
      status: status,
      cause: error,
      url: safeRequestUrl(error.requestOptions.uri),
      details: parsed?.details,
      trace: trace,
    );
    return switch (error.type) {
      DioExceptionType.connectionTimeout => ConnectionTimeoutException(
        message,
        context,
      ),
      DioExceptionType.sendTimeout => SendTimeoutException(message, context),
      DioExceptionType.receiveTimeout => ReceiveTimeoutException(
        message,
        context,
      ),
      DioExceptionType.connectionError => ConnectionException(message, context),
      DioExceptionType.badCertificate => CertificateException(message, context),
      DioExceptionType.cancel => RequestCancelledException(message, context),
      DioExceptionType.unknown => UnknownNetworkException(message, context),
      DioExceptionType.transformTimeout => TransformTimeoutException(
        message,
        context,
      ),
      DioExceptionType.badResponse => switch (status) {
        401 => UnauthorizedException(message, context),
        403 => ForbiddenException(message, context),
        404 => NotFoundException(message, context),
        final int value when validationStatuses.contains(value) =>
          ValidationException(message, context),
        final int value when value >= 500 && value <= 599 => ServerException(
          message,
          context,
        ),
        _ => BadResponseException(message, context),
      },
    };
  }
}

// Diagnostic context shared by exception constructors.
final class ExceptionContext {
  const ExceptionContext({
    this.status,
    this.cause,
    this.url,
    this.details,
    this.trace,
  });
  final int? status;
  final Object? cause;
  final Uri? url;
  final Object? details;
  final StackTrace? trace;
}

// ConnectionException transport failure.
class ConnectionException extends NetworkException {
  ConnectionException(super.message, ExceptionContext context)
    : super(
        statusCode: context.status,
        cause: context.cause,
        requestUrl: context.url,
        details: context.details,
        stackTrace: context.trace,
      );
}

// ConnectionTimeoutException transport failure.
class ConnectionTimeoutException extends NetworkException {
  ConnectionTimeoutException(super.message, ExceptionContext context)
    : super(
        statusCode: context.status,
        cause: context.cause,
        requestUrl: context.url,
        details: context.details,
        stackTrace: context.trace,
      );
}

// SendTimeoutException transport failure.
class SendTimeoutException extends NetworkException {
  SendTimeoutException(super.message, ExceptionContext context)
    : super(
        statusCode: context.status,
        cause: context.cause,
        requestUrl: context.url,
        details: context.details,
        stackTrace: context.trace,
      );
}

// ReceiveTimeoutException transport failure.
class ReceiveTimeoutException extends NetworkException {
  ReceiveTimeoutException(super.message, ExceptionContext context)
    : super(
        statusCode: context.status,
        cause: context.cause,
        requestUrl: context.url,
        details: context.details,
        stackTrace: context.trace,
      );
}

// CertificateException transport failure.
class CertificateException extends NetworkException {
  CertificateException(super.message, ExceptionContext context)
    : super(
        statusCode: context.status,
        cause: context.cause,
        requestUrl: context.url,
        details: context.details,
        stackTrace: context.trace,
      );
}

// RequestCancelledException transport failure.
class RequestCancelledException extends NetworkException {
  RequestCancelledException(super.message, ExceptionContext context)
    : super(
        statusCode: context.status,
        cause: context.cause,
        requestUrl: context.url,
        details: context.details,
        stackTrace: context.trace,
      );
}

// UnknownNetworkException transport failure.
class UnknownNetworkException extends NetworkException {
  UnknownNetworkException(super.message, ExceptionContext context)
    : super(
        statusCode: context.status,
        cause: context.cause,
        requestUrl: context.url,
        details: context.details,
        stackTrace: context.trace,
      );
}

// BadResponseException transport failure.
class BadResponseException extends NetworkException {
  BadResponseException(super.message, ExceptionContext context)
    : super(
        statusCode: context.status,
        cause: context.cause,
        requestUrl: context.url,
        details: context.details,
        stackTrace: context.trace,
      );
}

// UnauthorizedException transport failure.
class UnauthorizedException extends BadResponseException {
  UnauthorizedException(super.message, super.context);
}

// ForbiddenException transport failure.
class ForbiddenException extends BadResponseException {
  ForbiddenException(super.message, super.context);
}

// NotFoundException transport failure.
class NotFoundException extends BadResponseException {
  NotFoundException(super.message, super.context);
}

// ValidationException transport failure.
class ValidationException extends BadResponseException {
  ValidationException(super.message, super.context);
}

// ServerException transport failure.
class ServerException extends BadResponseException {
  ServerException(super.message, super.context);
}

// Response transformation exceeded its transport timeout.
class TransformTimeoutException extends NetworkException {
  TransformTimeoutException(super.message, ExceptionContext context)
    : super(
        statusCode: context.status,
        cause: context.cause,
        requestUrl: context.url,
        details: context.details,
        stackTrace: context.trace,
      );
}
