import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:reusable_network/reusable_network.dart';

// An offline demonstration; only the fake transport requires importing Dio.
Future<void> main() async {
  final dio = createDio(NetworkConfig(baseUrl: 'https://example.test/'));
  final adapter = DemoAdapter();
  dio.httpClientAdapter = adapter;
  final ApiClient client = DioApiClient(dio: dio);
  try {
    final item = await client.get<int>(
      '/items/1',
      config: RequestConfig(
        decoder: (data) => (data as Map<String, Object?>)['id'] as int,
      ),
    );
    print('Item ${item.data}; HTTP ${item.statusCode}; ${item.requestUrl}');
    final created = await client.post<Map<String, Object?>>(
      '/items',
      config: RequestConfig(body: {'name': 'Example'}),
    );
    print('Created ${created.data}; headers: ${created.headers}');
    final signal = RequestCancellation();
    final pending = client.get<Object?>(
      '/slow',
      config: RequestConfig(cancellation: signal),
    );
    await adapter.started.future;
    signal.cancel();
    await pending;
  } on RequestCancelledException catch (error) {
    print(error.message);
  } on NetworkException catch (error) {
    print('Request failed: ${error.message}');
  } finally {
    adapter.finish.complete(ResponseBody.fromString('', 204));
    client.close();
    dio.close(force: true);
  }
}

class DemoAdapter implements HttpClientAdapter {
  final started = Completer<void>();
  final finish = Completer<ResponseBody>();
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/slow') {
      started.complete();
      return finish.future;
    }
    return ResponseBody.fromString(
      '{"id":1}',
      options.method == 'POST' ? 201 : 200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
