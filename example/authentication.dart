import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:reusable_network/reusable_network.dart';

// Offline demonstration only: replace memory storage with secure application
// storage in production. No token values are printed.
Future<void> main() async {
  final store = DemoTokenProvider();
  final session = AuthSession(
    tokenProvider: store,
    sessionHandler: DemoSessionHandler(),
  );
  await session.replaceTokens(
    TokenPair(accessToken: 'demo-old', refreshToken: 'demo-refresh'),
  );
  final dio = createDio(NetworkConfig(baseUrl: 'https://example.test'));
  dio.httpClientAdapter = DemoAuthAdapter();
  final ApiClient client = DioApiClient(
    dio: dio,
    authentication: AuthenticationConfig(
      session: session,
      refreshHandler: DemoRefreshHandler(),
    ),
  );
  try {
    final responses = await Future.wait(
      List.generate(5, (index) => client.get<Object?>('/items/$index')),
    );
    print(
      'Completed ${responses.length} authenticated requests after refresh.',
    );
    final public = await client.get<Object?>(
      '/public',
      config: RequestConfig(
        metadata: {
          authRequestSettingsKey: const AuthRequestSettings(
            mode: AuthMode.none,
          ),
        },
      ),
    );
    print('Public endpoint status: ${public.statusCode}');
    await session.logout();
  } on NetworkException catch (error) {
    print(error.toDiagnostics());
  } finally {
    client.close();
    dio.close(force: true);
  }
}

class DemoTokenProvider implements TokenProvider {
  TokenPair? _tokens;
  @override
  Future<TokenPair?> readTokens() async => _tokens;
  @override
  Future<void> saveTokens(TokenPair tokens) async {
    _tokens = tokens;
  }

  @override
  Future<void> clearTokens() async {
    _tokens = null;
  }
}

class DemoRefreshHandler implements TokenRefreshHandler {
  @override
  Future<TokenPair> refresh(TokenPair currentTokens) async =>
      TokenPair(accessToken: 'demo-new', refreshToken: 'demo-rotated');
}

class DemoSessionHandler implements SessionHandler {
  @override
  Future<void> onSessionEnded(SessionEndReason reason) async {
    print('Session ended: ${reason.name}');
  }
}

class DemoAuthAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    '{}',
    options.path == '/public' ||
            options.headers['Authorization'] == 'Bearer demo-new'
        ? 200
        : 401,
    headers: {
      'content-type': ['application/json'],
    },
  );
  @override
  void close({bool force = false}) {}
}
