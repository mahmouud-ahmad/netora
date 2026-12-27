import 'package:dio/dio.dart';
import 'package:reusable_network/reusable_network.dart';
import 'package:test/test.dart';

void main() {
  late Dio dio;
  late DioApiClient client;
  late List<RequestOptions> sent;
  setUp(() {
    sent = [];
    dio = Dio(
      BaseOptions(
        baseUrl: 'https://fixture.invalid',
        headers: {'X-Mode': 'base'},
      ),
    );
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, next) {
          sent.add(options);
          next.resolve(
            Response<String>(
              requestOptions: options,
              statusCode: 200,
              data: 'ok',
            ),
          );
        },
      ),
    );
    client = DioApiClient(
      dio: dio,
      headersProvider: () => {'X-Mode': 'provider'},
      observability: ObservabilityConfig(
        correlation: CorrelationConfig(generator: () => 'fixed'),
      ),
    );
  });
  tearDown(() {
    client.close();
    dio.close(force: true);
  });
  test('per-request headers, query, and response type override defaults without mutating them', () async {
    final response = await client.get<String>(
      '/items',
      config: RequestConfig(
        headers: {'x-mode': 'explicit'},
        queryParameters: {'page': 2},
        responseType: NetworkResponseType.text,
      ),
    );
    expect(response.data, 'ok');
    expect(sent.single.headers['X-Mode'], 'explicit');
    expect(sent.single.uri.queryParameters['page'], '2');
    expect(sent.single.responseType, ResponseType.plain);
    expect(sent.single.headers['X-Request-ID'], 'fixed');
    expect(sent.single.followRedirects, isFalse);
    expect(dio.options.headers['X-Mode'], 'base');
  });
  test('an untrusted origin receives no caller correlation header', () async {
    await client.get<String>(
      'https://other.invalid/path',
      config: RequestConfig(headers: {'X-Request-ID': 'other'}),
    );
    expect(
      sent.single.headers.keys.map((k) => k.toLowerCase()),
      isNot(contains('x-request-id')),
    );
  });
  test('pre-cancelled work never enters the transport', () async {
    final cancellation = RequestCancellation()..cancel();
    await expectLater(
      client.get<String>(
        '/items',
        config: RequestConfig(cancellation: cancellation),
      ),
      throwsA(isA<RequestCancelledException>()),
    );
    expect(sent, isEmpty);
  });
}
