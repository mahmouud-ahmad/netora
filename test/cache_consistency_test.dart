import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:netora/netora.dart';
import 'package:netora/src/cache/cache_runtime.dart'
    show CacheOperation, CacheRuntime;
import 'package:test/test.dart';

ResponseBody _reply(String tag, {int status = 200, bool store = true}) =>
    ResponseBody.fromString(
      status == 304 ? '' : jsonEncode({'value': tag}),
      status,
      headers: {
        'content-type': ['application/json'],
        'etag': ['"$tag"'],
        'cache-control': [store ? 'private, max-age=60' : 'no-store'],
      },
    );

final class _Adapter implements HttpClientAdapter {
  final FutureOr<ResponseBody> Function(RequestOptions) respond;
  _Adapter(this.respond);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}

DioApiClient _client(
  CacheConfig config,
  FutureOr<ResponseBody> Function(RequestOptions) respond,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://cache.invalid'))
    ..httpClientAdapter = _Adapter(respond);
  final client = DioApiClient(dio: dio, cache: config);
  addTearDown(() {
    client.close();
    dio.close(force: true);
  });
  return client;
}

CacheConfig _config(CacheStore store) => CacheConfig(
  enabled: true,
  policy: CachePolicy.networkFirst,
  store: store,
  clock: () => DateTime.utc(2026, 1, 1),
);

Future<String> _seed(DioApiClient client) async =>
    (await client.get<Object?>('/item')).cache!.entryKey!;

// A custom store with the original public interface. Round-trip entries
// through the versioned schema and optionally stop just before publication.
final class _Store implements CacheStore {
  final data = MemoryCacheStore();
  final arrived = Completer<void>();
  final resume = Completer<void>();
  bool pause = false;
  @override
  Future<bool> write(
    CacheEntry entry, {
    required int expectedRevision,
    required String? expectedEntryId,
    required bool Function() isValid,
  }) async {
    if (pause) {
      pause = false;
      arrived.complete();
      await resume.future;
    }
    return data.write(
      CacheEntry.fromJson(entry.toJson()),
      expectedRevision: expectedRevision,
      expectedEntryId: expectedEntryId,
      isValid: isValid,
    );
  }

  @override
  Future<void> delete(String key) =>
      throw StateError('Unexpected unconditional delete');
  @override
  Future<CacheEntry?> read(String key) => data.read(key);
  @override
  Future<int> revision() => data.revision();
  @override
  Future<void> clear() => data.clear();
  @override
  Future<void> invalidateResource(String key) => data.invalidateResource(key);
  @override
  Future<void> invalidateScope(String scope) => data.invalidateScope(scope);
  @override
  Future<void> pruneExpired(DateTime now) => data.pruneExpired(now);
}

void main() {
  for (final scenario in ['unchanged', 'replaced', 'closed']) {
    test('credential discovered at commit with candidate $scenario', () async {
      final store = MemoryCacheStore();
      final runtime = CacheRuntime(
        _config(store),
        Uri.parse('https://cache.invalid'),
        const DioErrorMapper(),
      );
      final credentials = <String>[];
      Future<CacheOperation> prepare() async => (await runtime.prepare(
        RequestOptions(path: 'https://cache.invalid/item'),
        scope: const CacheScopeContext(
          sessionIdentity: null,
          generation: null,
          authenticated: false,
        ),
        allowed: true,
        checkActive: () {},
        credentials: credentials,
      ))!;
      final seed = await prepare();
      CacheEntry value(String text) => CacheEntry(
        key: seed.key,
        resourceKey: seed.resourceKey,
        scope: seed.context.scope,
        payload: text,
        payloadType: CachePayloadType.text,
        statusCode: 200,
        headers: const {},
        storedAt: DateTime.utc(2026),
        freshUntil: DateTime.utc(2027),
        noCache: false,
        mustRevalidate: false,
      );
      seed.pending = value('original');
      await seed.commit();
      final operation = await prepare();
      expect(operation.entry?.payload, 'original');
      operation.pending = value('contains synthetic-credential');
      if (scenario == 'replaced') {
        final next = await prepare();
        next.pending = value('newer');
        await next.commit();
      }
      if (scenario == 'closed') runtime.close();
      credentials.add('synthetic-credential');
      await operation.commit();
      expect((await store.read(seed.key))?.payload, switch (scenario) {
        'replaced' => 'newer',
        'closed' => 'original',
        _ => null,
      });
    });
  }

  for (final status in [200, 304]) {
    for (final close in [false, true]) {
      test(
        'late $status no-store preserves ${close ? 'closed store' : 'successor'}',
        () async {
          final store = MemoryCacheStore();
          final config = _config(store);
          final arrived = Completer<void>(), release = Completer<void>();
          addTearDown(() {
            if (!release.isCompleted) release.complete();
          });
          var calls = 0;
          final a = _client(config, (o) async {
            if (++calls == 1) return _reply('E');
            expect(o.headers['If-None-Match'], '"E"');
            arrived.complete();
            await release.future;
            return _reply('E', status: status, store: false);
          });
          final key = await _seed(a);
          final slow = a.get<Object?>('/item');
          await arrived.future.timeout(const Duration(seconds: 3));
          if (close) {
            a.close();
          } else {
            final b = _client(config, (_) => _reply('F'));
            expect(await _seed(b), key);
          }
          final prior = (await store.read(key))!;
          expect(prior.decodePayload(), {'value': close ? 'E' : 'F'});
          final size = store.bytesUsed;
          release.complete();
          if (status == 304) {
            await expectLater(slow, throwsA(isA<CacheValidationException>()));
          } else {
            expect((await slow).cache!.source, CacheSource.network);
          }
          expect((await store.read(key))!.validationId, prior.validationId);
          expect(store.bytesUsed, size);
          expect(await store.revision(), 0);
        },
      );
    }
    test('$status no-store removes only its original candidate', () async {
      final store = MemoryCacheStore();
      var calls = 0;
      final client = _client(
        _config(store),
        (o) => o.path == '/other'
            ? _reply('other')
            : _reply(
                'E',
                status: ++calls == 1 ? 200 : status,
                store: calls == 1,
              ),
      );
      final key = await _seed(client);
      final other = (await client.get<Object?>('/other')).cache!.entryKey!;
      final previous = await store.read(other);
      await client.get<Object?>('/item');
      expect(await store.read(key), isNull);
      expect(await store.revision(), 1);
      expect(store.bytesUsed, previous!.sizeBytes);
      expect((await store.read(other))!.validationId, previous.validationId);
    });
  }

  for (final action in ['close', 'replace', 'invalidate']) {
    for (final cacheable in [true, false]) {
      test(
        'custom store checks $action at publication (cacheable=$cacheable)',
        () async {
          final store = _Store();
          addTearDown(() {
            if (!store.resume.isCompleted) store.resume.complete();
          });
          final config = _config(store);
          var calls = 0;
          final a = _client(
            config,
            (_) => ++calls == 1 ? _reply('E') : _reply('A', store: cacheable),
          );
          final key = await _seed(a);
          store.pause = true;
          final pending = a.get<Object?>('/item');
          await store.arrived.future.timeout(const Duration(seconds: 3));
          switch (action) {
            case 'close':
              a.close();
            case 'replace':
              final b = _client(config, (_) => _reply('F'));
              expect(await _seed(b), key);
            case 'invalidate':
              await store.clear();
          }
          final previous = await store.read(key);
          expect(
            previous?.decodePayload(),
            action == 'invalidate'
                ? null
                : {'value': action == 'close' ? 'E' : 'F'},
          );
          store.resume.complete();
          expect((await pending).data, {'value': 'A'});
          expect((await store.read(key))?.validationId, previous?.validationId);
          expect(await store.revision(), action == 'invalidate' ? 1 : 0);
        },
      );
    }
  }

  test(
    'a custom eviction cannot serve stale bytes and can be replaced',
    () async {
      final store = _Store();
      var calls = 0;
      final client = _client(_config(store), (o) {
        if (++calls == 1) return _reply('E');
        if (calls == 2) return _reply('A', store: false);
        expect(o.headers.containsKey('If-None-Match'), isFalse);
        return _reply('F');
      });
      final key = await _seed(client);
      await client.get<Object?>('/item');
      final retired = (await store.read(key))!;
      expect(retired.payload, isEmpty);
      expect(retired.headers.containsKey('etag'), isFalse);
      await expectLater(
        client.get<Object?>(
          '/item',
          config: RequestConfig(
            metadata: {
              cacheRequestSettingsKey: CacheRequestSettings(
                policy: CachePolicy.cacheOnly,
                allowStale: true,
              ),
            },
          ),
        ),
        throwsA(isA<CacheMissException>()),
      );
      expect(calls, 2);
      await client.get<Object?>('/item');
      expect((await store.read(key))!.decodePayload(), {'value': 'F'});
    },
  );

  test(
    'closing a client revokes retained controller but not the store owner',
    () async {
      final store = MemoryCacheStore();
      final client = _client(_config(store), (_) => _reply('E'));
      final key = await _seed(client);
      final controller = client.cache;
      client.close();
      for (final action in <Future<void> Function()>[
        controller.clear,
        () => controller.invalidateEntry(key),
        () => controller.invalidateScope('other'),
        () => controller.invalidateResource('other'),
        () => controller.pruneExpired(DateTime.utc(2030)),
      ]) {
        await expectLater(action(), throwsStateError);
      }
      expect(await store.revision(), 0);
      expect(store.length, 1);
      await CacheController(store).invalidateEntry(key);
      expect(store.length, 0);
      expect(await store.revision(), 1);
    },
  );
}
