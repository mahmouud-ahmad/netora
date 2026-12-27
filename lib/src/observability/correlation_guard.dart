import 'package:dio/dio.dart';

import 'events.dart';
import 'shared_interceptor.dart';

const correlationMetadataKey = 'reusable_network.correlation.guard';

// Internal per-logical destination boundary; no identifier value is retained.
final class CorrelationGuardState {
  CorrelationGuardState(this.config, Set<Uri> origins)
    : origins = Set.unmodifiable(origins);
  final CorrelationConfig config;
  final Set<Uri> origins;
  bool permits(Uri uri) =>
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      config.redirectControlSupported &&
      origins.any(
        (origin) =>
            origin.scheme == uri.scheme &&
            origin.host == uri.host &&
            origin.port == uri.port,
      );
  @override
  String toString() => 'CorrelationGuardState(redacted)';
}

// Shared configuration-free guard installed after preconfigured interceptors.
final class CorrelationGuardInterceptor extends Interceptor
    with SharedInterceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final state = options.extra[correlationMetadataKey];
    if (state is CorrelationGuardState) {
      final name = state.config.headerName.toLowerCase();
      if (!state.permits(options.uri)) {
        options.headers = <String, Object?>{
          for (final entry in options.headers.entries)
            if (entry.key.toLowerCase() != name) entry.key: entry.value,
        };
      } else if (options.headers.keys.any((key) => key.toLowerCase() == name)) {
        options.followRedirects = false;
      }
    }
    handler.next(options);
  }
}
