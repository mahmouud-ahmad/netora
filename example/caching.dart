import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:reusable_network/reusable_network.dart';

// No real HTTP traffic: deterministic example for VM and JS compilation.
final class ExampleCacheAdapter implements HttpClientAdapter {
  bool offline = false;
  int calls = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (offline) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    final conditional = options.headers['If-None-Match'] == '"demo-v1"';
    return ResponseBody.fromString(
      conditional ? '' : '{"message":"cached representation"}',
      conditional ? 304 : 200,
      headers: {
        'content-type': ['application/json'],
        'cache-control': ['private, max-age=2'],
        'etag': ['"demo-v1"'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<void> main() async {
  var now = DateTime.utc(2026, 10, 14);
  final dio = createDio(NetworkConfig(baseUrl: 'https://offline-example.test'));
  final adapter = ExampleCacheAdapter();
  dio.httpClientAdapter = adapter;
  final client = DioApiClient(
    dio: dio,
    cache: CacheConfig(
      enabled: true,
      clock: () => now,
      redirectControlSupported: true,
    ),
  );
  try {
    final first = await client.get<Map<String, dynamic>>('/document');
    print('First request: ${first.cache!.source.name}');
    print(
      'Second request: ${(await client.get<Object?>('/document')).cache!.source.name}',
    );
    now = now.add(const Duration(seconds: 3));
    try {
      await client.get<Object?>(
        '/document',
        config: RequestConfig(
          metadata: {
            cacheRequestSettingsKey: CacheRequestSettings(
              policy: CachePolicy.cacheOnly,
            ),
          },
        ),
      );
    } on CacheMissException {
      print('Expired: validation required');
    }
    final validated = await client.get<Object?>('/document');
    print('Conditional validation: ${validated.cache!.source.name}');
    now = now.add(const Duration(seconds: 3));
    adapter.offline = true;
    final fallback = await client.get<Object?>(
      '/document',
      config: RequestConfig(
        metadata: {
          cacheRequestSettingsKey: CacheRequestSettings(
            policy: CachePolicy.networkFirst,
            offlineFallback: true,
            allowStale: true,
          ),
        },
      ),
    );
    print(
      'Offline fallback: ${fallback.cache!.source.name}, stale: ${fallback.cache!.isStale}',
    );
    await client.cache.invalidateResource(fallback.cache!.resourceKey!);
    try {
      await client.get<Object?>(
        '/document',
        config: RequestConfig(
          metadata: {
            cacheRequestSettingsKey: CacheRequestSettings(
              policy: CachePolicy.cacheOnly,
            ),
          },
        ),
      );
    } on CacheMissException {
      print('Invalidated: cache miss');
    }
    print('Physical adapter attempts: ${adapter.calls}');
  } finally {
    client.close();
    dio.close(force: true);
  }
}
