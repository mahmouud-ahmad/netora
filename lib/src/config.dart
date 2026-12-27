import 'cancellation.dart';

// Supported wire representations. Streams remain transport-specific.
enum NetworkResponseType { json, text, bytes }

// Supported HTTP methods.
enum HttpMethod { get, post, put, patch, delete, head }

// Converts transport data to a consumer-owned type. Errors propagate unchanged.
typedef ResponseDecoder<T> = T Function(Object? data);

// Determines whether an HTTP status is accepted.
typedef StatusValidator = bool Function(int? status);

// Transport-independent upload/download progress callback.
typedef NetworkProgressCallback = void Function(int transferred, int total);

// Immutable timeout settings. Zero disables a timeout; negatives are invalid.
final class TimeoutConfig {
  TimeoutConfig({
    this.connect = const Duration(seconds: 30),
    this.send = const Duration(seconds: 30),
    this.receive = const Duration(seconds: 30),
  }) {
    for (final value in [connect, send, receive]) {
      if (value.isNegative) throw ArgumentError('Timeout must be nonnegative');
    }
  }
  final Duration connect;
  final Duration send;
  final Duration receive;
}

// Immutable client defaults; environment selection belongs to the consumer.
final class NetworkConfig {
  NetworkConfig({
    required this.baseUrl,
    TimeoutConfig? timeouts,
    Map<String, Object?> headers = const {},
    this.contentType = 'application/json',
    this.responseType = NetworkResponseType.json,
    this.followRedirects = true,
    this.maxRedirects = 5,
    this.validateStatus,
  }) : timeouts = timeouts ?? TimeoutConfig(),
       headers = Map.unmodifiable(headers) {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError(
        'Expected HTTP(S) base URL without credentials, query or fragment',
      );
    }
    if (maxRedirects < 0) {
      throw ArgumentError('maxRedirects must be nonnegative');
    }
  }
  final String baseUrl;
  final TimeoutConfig timeouts;
  final Map<String, Object?> headers;
  final String contentType;
  final NetworkResponseType responseType;
  final bool followRedirects;
  final int maxRedirects;
  final StatusValidator? validateStatus;

  // Copy defaults. Set [clearStatusValidator] to restore Dio's status policy.
  NetworkConfig copyWith({
    String? baseUrl,
    TimeoutConfig? timeouts,
    Map<String, Object?>? headers,
    String? contentType,
    NetworkResponseType? responseType,
    bool? followRedirects,
    int? maxRedirects,
    StatusValidator? validateStatus,
    bool clearStatusValidator = false,
  }) => NetworkConfig(
    baseUrl: baseUrl ?? this.baseUrl,
    timeouts: timeouts ?? this.timeouts,
    headers: headers ?? this.headers,
    contentType: contentType ?? this.contentType,
    responseType: responseType ?? this.responseType,
    followRedirects: followRedirects ?? this.followRedirects,
    maxRedirects: maxRedirects ?? this.maxRedirects,
    validateStatus: clearStatusValidator
        ? null
        : validateStatus ?? this.validateStatus,
  );
}

// Request overrides take precedence over client defaults. Maps are shallow
// snapshots; body objects and nested values remain owned by the caller.
// Null timeout overrides inherit defaults; zero disables a timeout.
final class RequestConfig<T> {
  RequestConfig({
    Map<String, Object?> headers = const {},
    Map<String, Object?> queryParameters = const {},
    Map<String, Object?> metadata = const {},
    this.body,
    this.sendTimeout,
    this.receiveTimeout,
    this.responseType,
    this.contentType,
    this.followRedirects,
    this.maxRedirects,
    this.validateStatus,
    this.decoder,
    this.cancellation,
    this.onSendProgress,
    this.onReceiveProgress,
  }) : headers = Map.unmodifiable(headers),
       queryParameters = Map.unmodifiable(queryParameters),
       metadata = Map.unmodifiable(metadata) {
    if ((sendTimeout?.isNegative ?? false) ||
        (receiveTimeout?.isNegative ?? false)) {
      throw ArgumentError('Timeout must be nonnegative');
    }
    if (maxRedirects != null && maxRedirects! < 0) {
      throw ArgumentError('maxRedirects must be nonnegative');
    }
  }
  final Map<String, Object?> headers;
  final Map<String, Object?> queryParameters;
  final Map<String, Object?> metadata;
  final Object? body;
  final Duration? sendTimeout;
  final Duration? receiveTimeout;
  final NetworkResponseType? responseType;
  final String? contentType;
  final bool? followRedirects;
  final int? maxRedirects;
  final StatusValidator? validateStatus;
  final ResponseDecoder<T>? decoder;
  final RequestCancellation? cancellation;
  final NetworkProgressCallback? onSendProgress;
  final NetworkProgressCallback? onReceiveProgress;

  /// Rebind only the cancellation signal when a request gets a new attempt.
  RequestConfig<T> withCancellation(RequestCancellation signal) =>
      RequestConfig<T>(
        headers: headers,
        queryParameters: queryParameters,
        metadata: metadata,
        body: body,
        sendTimeout: sendTimeout,
        receiveTimeout: receiveTimeout,
        responseType: responseType,
        contentType: contentType,
        followRedirects: followRedirects,
        maxRedirects: maxRedirects,
        validateStatus: validateStatus,
        decoder: decoder,
        cancellation: signal,
        onSendProgress: onSendProgress,
        onReceiveProgress: onReceiveProgress,
      );
}
