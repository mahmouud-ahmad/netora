import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:reusable_network/reusable_network.dart';

// Fully offline example. The scheduler advances fake elapsed time, not wall time.
Future<void> main() async {
  final clock = DemoClock();
  final dio = createDio(NetworkConfig(baseUrl: 'https://example.test'));
  dio.httpClientAdapter = DemoReliableAdapter(clock);
  final client = DioApiClient(
    dio: dio,
    clock: clock,
    retry: RetryConfig(
      enabled: true,
      maxRetries: 2,
      initialDelay: const Duration(milliseconds: 100),
      jitter: RetryJitter.none,
      scheduler: DemoScheduler(clock),
    ),
    observability: ObservabilityConfig(
      enableLogging: true,
      enableMetrics: true,
      correlation: CorrelationConfig(),
      logger: (event) => print(jsonEncode(event.toDiagnostics())),
      metricsObserver: (metric) {
        if (metric.kind == NetworkMetricKind.requestCompleted) {
          print(jsonEncode(metric.toDiagnostics()));
        }
      },
    ),
  );
  try {
    final response = await client.get<Map<String, Object?>>('/example');
    print('Recovered after transient failure: HTTP ${response.statusCode}');
  } on NetworkException catch (error) {
    print(jsonEncode(error.toDiagnostics()));
  } finally {
    client.close();
    dio.close(force: true);
  }
}

class DemoClock implements MonotonicClock {
  @override
  Duration elapsed = Duration.zero;
}

class DemoScheduler implements RetryScheduler {
  DemoScheduler(this.clock);
  final DemoClock clock;
  @override
  Future<void> wait(Duration delay, RequestCancellation cancellation) async {
    if (cancellation.isCancelled) {
      throw RequestCancelledException('Cancelled', const ExceptionContext());
    }
    clock.elapsed += delay;
  }
}

class DemoReliableAdapter implements HttpClientAdapter {
  DemoReliableAdapter(this.clock);
  final DemoClock clock;
  int attempts = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    attempts++;
    clock.elapsed += const Duration(milliseconds: 5);
    if (options.headers['X-Request-ID'] == null) {
      throw StateError('Missing demo correlation ID');
    }
    return ResponseBody.fromString(
      '{"example":true}',
      attempts == 1 ? 503 : 200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
