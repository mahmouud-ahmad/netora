part of 'dio_client.dart';

extension _RequestOptions on DioApiClient {
  RequestOptions _compose<T>(
    HttpMethod method,
    String url,
    RequestConfig<T> settings,
    Map<String, Object?> metadata,
    CancelToken token, {
    required bool streamResponse,
  }) {
    final headers = <String, Object?>{
      ..._dio.options.headers,
      ...?headersProvider?.call(),
    };
    for (final entry in settings.headers.entries) {
      headers.removeWhere(
        (key, _) => key.toLowerCase() == entry.key.toLowerCase(),
      );
      headers[entry.key] = entry.value;
    }
    return Options(
      method: method.name.toUpperCase(),
      headers: headers,
      extra: metadata,
      sendTimeout: settings.sendTimeout,
      receiveTimeout: settings.receiveTimeout,
      responseType: settings.responseType == null
          ? null
          : _responseType(settings.responseType!),
      receiveDataWhenStatusError: streamResponse ? false : null,
      contentType: settings.contentType,
      followRedirects: settings.followRedirects,
      maxRedirects: settings.maxRedirects,
      validateStatus: settings.validateStatus,
    ).compose(
      _dio.options,
      url,
      data: settings.body,
      queryParameters: settings.queryParameters,
      cancelToken: token,
      onSendProgress: settings.onSendProgress,
      onReceiveProgress: settings.onReceiveProgress,
    );
  }

  (RetryConfig, RetryRequestSettings) _prepareReplay(
    RequestOptions base,
    Map<String, Object?> metadata, {
    required bool transfer,
  }) {
    final override =
        metadata[retryRequestSettingsKey] as RetryRequestSettings? ??
        const RetryRequestSettings();
    var retry = override.config ?? _retry;
    if (isRefreshOperation && override.config == null) retry = RetryConfig();
    if ((retry.enabled || !transfer && _cache.considers(base)) &&
        isReplayableBody(base.data)) {
      base.data = snapshotBody(base.data);
      if (isReplayableBody(base.queryParameters)) {
        base.queryParameters =
            snapshotBody(base.queryParameters) as Map<String, Object?>;
      }
      if (isReplayableBody(base.headers)) {
        base.headers = snapshotBody(base.headers) as Map<String, Object?>;
      }
    }

    return (retry, override);
  }

  void _applyCorrelation(
    RequestOptions options,
    RequestObservation? observation,
  ) {
    final config = _observability.correlation;
    if (config == null) return;
    options.extra[correlationMetadataKey] = CorrelationGuardState(
      config,
      _correlationOrigins,
    );
    final uri = options.uri;
    final trusted =
        uri.scheme == 'https' &&
        uri.userInfo.isEmpty &&
        config.redirectControlSupported &&
        _correlationOrigins.any(
          (origin) =>
              origin.scheme == uri.scheme &&
              origin.host == uri.host &&
              origin.port == uri.port,
        );
    String? existing;
    for (final entry in options.headers.entries) {
      if (entry.key.toLowerCase() == config.headerName.toLowerCase()) {
        existing = entry.value is String ? entry.value as String : null;
      }
    }
    // Rebuild Dio's custom-equality map instead of deleting and reinserting keys.
    final headers = <String, Object?>{
      for (final entry in options.headers.entries)
        if (entry.key.toLowerCase() != config.headerName.toLowerCase())
          entry.key: entry.value,
    };
    String? id;
    if (trusted) {
      if (existing != null && !config.overwriteExisting) {
        id = existing;
      } else {
        try {
          id =
              identical(config.generator, generateCorrelationId) &&
                  observation != null
              ? observation.requestId
              : config.generator();
        } catch (_) {
          /* Correlation generation is optional and must not break transport. */
        }
      }
    }
    if (id != null &&
        id.isNotEmpty &&
        id.length <= 128 &&
        RegExp(r'^[\x21-\x7e]+$').hasMatch(id)) {
      headers[config.headerName] = id;
      options.followRedirects = false;
    }
    options.headers = headers;
  }
}
