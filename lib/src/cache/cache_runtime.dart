import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../errors.dart';
import '../auth/contracts.dart';
import '../replay.dart';
import 'cache_config.dart';
import 'cache_control.dart';
import 'cache_controller.dart';
import 'cache_entry.dart';
import 'cache_key.dart';
import 'cache_store.dart';
import 'memory_cache_store.dart';

bool sensitiveCacheName(String value) => RegExp(
  r'authorization|cookie|token|password|secret|credential|api[-_]?key',
  caseSensitive: false,
).hasMatch(value);

final class CacheRuntime {
  CacheRuntime(this.config, this.origin, this.errorMapper)
    : _securityKeys = config.keyStrategy is HmacCacheKeyStrategy
          ? config.keyStrategy as HmacCacheKeyStrategy
          : HmacCacheKeyStrategy(),
      store =
          config.store ??
          MemoryCacheStore(
            maxEntries: config.maxEntries,
            maxBytes: config.maxBytes,
          ) {
    controller = clientCacheController(store, emit, () => _closed);
  }
  final CacheConfig config;
  final Uri origin;
  final CacheStore store;
  final DioErrorMapper errorMapper;
  final HmacCacheKeyStrategy _securityKeys;
  String protectScope(String scope) => _securityKeys.protectScope(scope);
  String keyFor(CacheKeyContext context, {required bool resourceOnly}) {
    final mandatory = _securityKeys.keyFor(context, resourceOnly: resourceOnly);
    if (identical(_securityKeys, config.keyStrategy)) return mandatory;
    return _securityKeys.protectScope(
      jsonEncode([
        mandatory,
        config.keyStrategy.keyFor(context, resourceOnly: resourceOnly),
      ]),
    );
  }

  late final CacheController controller;
  bool _closed = false;
  DateTime? _latestClock;
  bool clockReliable = true;
  DateTime now() {
    final value = config.clock().toUtc();
    clockReliable = _latestClock == null || !value.isBefore(_latestClock!);
    if (clockReliable) _latestClock = value;
    return value;
  }

  void emit(CacheEvent event) {
    if (!_closed) config.observability.emit(event);
  }

  void close() {
    _closed = true;
  }

  void release() {
    if (config.store == null) store.clear();
  }

  bool get writable => !_closed;
  bool considers(RequestOptions request) {
    if (!config.enabled) return false;
    final policy =
        (request.extra[cacheRequestSettingsKey] as CacheRequestSettings?)
            ?.policy ??
        config.policy;
    if (policy == CachePolicy.networkOnly || policy == CachePolicy.noStore) {
      return false;
    }
    if (!config.enabled ||
        !config.redirectControlSupported ||
        !['GET', 'HEAD'].contains(request.method) ||
        request.data != null ||
        !isReplayableBody(request.queryParameters) ||
        request.responseType == ResponseType.stream ||
        request.uri.userInfo.isNotEmpty) {
      return false;
    }
    final uri = request.uri;
    if (uri.scheme != origin.scheme ||
        uri.host != origin.host ||
        uri.port != origin.port) {
      return false;
    }
    if (request.headers.keys.any(sensitiveCacheName) ||
        request.uri.queryParameters.keys.any(sensitiveCacheName)) {
      return false;
    }
    if (request.headers.keys.any(
      (h) => [
        'range',
        'if-range',
        'if-none-match',
        'if-modified-since',
      ].contains(h.toLowerCase()),
    )) {
      return false;
    }
    if (request.uri.path
        .split('/')
        .any(
          (p) => {
            'auth',
            'oauth',
            'login',
            'logout',
            'token',
            'refresh',
          }.contains(p.toLowerCase()),
        )) {
      return false;
    }
    return true;
  }

  Future<CacheOperation?> prepare(
    RequestOptions base, {
    required CacheScopeContext scope,
    required bool allowed,
    required void Function() checkActive,
    required List<String> credentials,
    String? correlationHeader,
  }) async {
    final settings =
        base.extra[cacheRequestSettingsKey] as CacheRequestSettings? ??
        CacheRequestSettings();
    final policy = settings.policy ?? config.policy;
    if (policy == CachePolicy.networkOnly || policy == CachePolicy.noStore) {
      return null;
    }
    final requestControl = CacheControl.parse(
      _header(base.headers, 'cache-control') ?? _header(base.headers, 'pragma'),
    );
    if (!allowed ||
        !considers(base) ||
        requestControl.noStore ||
        requestControl.unsupported) {
      if (policy == CachePolicy.cacheOnly) throw const CacheMissException();
      return null;
    }
    final headers = <String, String>{};
    for (final entry in base.headers.entries) {
      final name = entry.key.toLowerCase();
      if (name == correlationHeader?.toLowerCase() ||
          {'cache-control', 'pragma'}.contains(name)) {
        continue;
      }
      final value = entry.value;
      if (value is! String &&
          value is! num &&
          value is! bool &&
          value != null) {
        if (policy == CachePolicy.cacheOnly) throw const CacheMissException();
        return null;
      }
      headers[name] = value?.toString() ?? '';
    }
    final protectedScope = protectScope(config.scopeStrategy.scopeFor(scope));
    final context = CacheKeyContext(
      method: base.method,
      uri: base.uri,
      scope: protectedScope,
      headers: headers,
      representation: base.responseType.name,
    );
    if (!config.eligibility.allowsRequest(context)) {
      if (policy == CachePolicy.cacheOnly) throw const CacheMissException();
      return null;
    }
    final operation = CacheOperation(
      this,
      base,
      context,
      settings,
      policy,
      requestControl,
      checkActive,
      credentials,
      correlationHeader,
    );
    await operation.lookup();
    return operation;
  }
}

String? _header(Map<String, Object?> headers, String name) {
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == name) return entry.value?.toString();
  }
  return null;
}

final class CacheOperation {
  CacheOperation(
    this.runtime,
    this.base,
    this.context,
    this.settings,
    this.policy,
    this.requestControl,
    this.checkActive,
    this.credentials,
    this.correlationHeader,
  ) : key = runtime.keyFor(context, resourceOnly: false),
      resourceKey = runtime.keyFor(context, resourceOnly: true) {
    if ([
      key,
      resourceKey,
      context.scope,
    ].any((k) => !RegExp(r'^[a-f0-9]{64}$').hasMatch(k))) {
      throw ArgumentError(
        'Cache strategy must return opaque 256-bit identifiers',
      );
    }
  }
  final CacheRuntime runtime;
  final RequestOptions base;
  final CacheKeyContext context;
  final CacheRequestSettings settings;
  final CachePolicy policy;
  final CacheControl requestControl;
  final void Function() checkActive;
  final List<String> credentials;
  final String? correlationHeader;
  final String key, resourceKey;
  int revision = -1;
  CacheEntry? entry, pending;
  String? _expectedEntryId;
  bool storageUsable = true;
  CacheResponseInfo? info;
  String? observedAuthorization;
  CacheConfig get config => runtime.config;
  DateTime now() => runtime.now();
  void event(
    CacheEventKind kind, {
    Duration duration = Duration.zero,
    int? status,
  }) => runtime.emit(
    CacheEvent(
      kind,
      duration: duration.isNegative ? Duration.zero : duration,
      statusCode: status,
    ),
  );
  Future<T?> storage<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (error, trace) {
      storageUsable = false;
      event(CacheEventKind.storageFailure);
      if (config.failOnStorageError || policy == CachePolicy.cacheOnly) {
        throw CacheStorageException(cause: error, stackTrace: trace);
      }
      return null;
    }
  }

  Future<void> lookup() async {
    checkActive();
    final started = now();
    revision = await storage(runtime.store.revision) ?? -1;
    checkActive();
    if (!runtime.writable) return;
    entry = await storage<CacheEntry?>(() => runtime.store.read(key));
    checkActive();
    if (entry != null &&
        (entry!.key != key ||
            entry!.scope != context.scope ||
            entry!.resourceKey != resourceKey ||
            entry!.sizeBytes > config.maxEntryBytes ||
            !safePayload(entry!.decodePayload(), credentials))) {
      entry = null;
    }
    if (!await currentRevision()) entry = null;
    _expectedEntryId = entry?.validationId;
    // Keep the identity for the next conditional write, but never deliver
    // a custom store's empty eviction marker or send validators for it.
    final candidate = entry;
    if (candidate != null &&
        candidate.payloadType == CachePayloadType.empty &&
        candidate.noCache &&
        candidate.mustRevalidate &&
        candidate.freshUntil.microsecondsSinceEpoch == 0) {
      entry = null;
    }
    checkActive();
    event(
      entry == null ? CacheEventKind.miss : CacheEventKind.hit,
      duration: now().difference(started),
    );
    if (entry != null && !fresh(entry!)) event(CacheEventKind.expiration);
  }

  Future<bool> currentRevision() async {
    if (!storageUsable) return false;
    final current = await storage(runtime.store.revision);
    checkActive();
    return current == revision;
  }

  bool _canPublish() {
    if (!runtime.writable || !storageUsable) return false;
    try {
      checkActive();
      return runtime.writable;
    } catch (_) {
      return false;
    }
  }

  // Only the representation observed by this request may be retired.
  // CacheStore.delete is unconditional, even after a successful read.
  Future<bool> _evictCandidate() async {
    final candidate = entry;
    if (candidate == null || !_canPublish()) return false;
    final store = runtime.store;
    if (store is MemoryCacheStore) {
      if (!removeMatchingMemoryEntry(
        store,
        key,
        revision,
        candidate.validationId,
      )) {
        return false;
      }
      // Only a successful physical deletion owns this revision increment.
      revision++;
      return true;
    }

    // Existing adapters already provide atomic compare-and-swap via write.
    // Replace the old payload with an expired, non-reusable entry. Never
    // follow this with a key-only delete: a successor could already exist.
    final expired = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final marker = CacheEntry(
      key: key,
      resourceKey: resourceKey,
      scope: context.scope,
      payload: '',
      payloadType: CachePayloadType.empty,
      statusCode: 200,
      headers: const {
        'cache-control': ['no-cache, must-revalidate'],
      },
      storedAt: expired,
      freshUntil: expired,
      noCache: true,
      mustRevalidate: true,
    );
    return await storage(
          () => store.write(
            marker,
            expectedRevision: revision,
            expectedEntryId: candidate.validationId,
            isValid: _canPublish,
          ),
        ) ==
        true;
  }

  bool fresh(CacheEntry candidate) {
    final instant = now();
    if (!runtime.clockReliable ||
        requestControl.noCache ||
        requestControl.maxAge == 0 ||
        !candidate.isFresh(instant)) {
      return false;
    }
    final requestAge = requestControl.maxAge;
    if (requestAge != null &&
        currentAge(candidate) > Duration(seconds: requestAge)) {
      return false;
    }
    if (settings.ttl != null && currentAge(candidate) >= settings.ttl!) {
      return false;
    }
    final minFresh = CacheControl.seconds(
      requestControl.directives['min-fresh'],
    );
    return minFresh == null ||
        now().add(Duration(seconds: minFresh)).isBefore(candidate.freshUntil);
  }

  bool usable(CacheEntry candidate) =>
      fresh(candidate) ||
      (settings.allowStale ?? config.allowStale) &&
          runtime.clockReliable &&
          !candidate.noCache &&
          !candidate.mustRevalidate &&
          candidate.initialAge < const Duration(seconds: 2147483648) &&
          requestControl.maxAge != 0 &&
          !requestControl.noCache &&
          (requestControl.maxAge == null ||
              currentAge(candidate) <=
                  Duration(seconds: requestControl.maxAge!)) &&
          (settings.ttl == null || currentAge(candidate) < settings.ttl!) &&
          (CacheControl.seconds(requestControl.directives['max-stale']) ==
                  null ||
              now().difference(candidate.freshUntil) <=
                  Duration(
                    seconds: CacheControl.seconds(
                      requestControl.directives['max-stale'],
                    )!,
                  )) &&
          !requestControl.directives.containsKey('min-fresh') &&
          !now().isBefore(candidate.storedAt) &&
          now().difference(candidate.freshUntil) <= config.maxStale;
  Duration currentAge(CacheEntry candidate) =>
      candidate.initialAge + now().difference(candidate.storedAt);

  CacheResponseInfo source(CacheSource source, {bool stale = false}) =>
      CacheResponseInfo(
        source: source,
        isStale: stale,
        entryKey: key,
        resourceKey: resourceKey,
        scope: context.scope,
      );
  Response<Object?> fromEntry(
    CacheEntry candidate,
    CacheSource origin, {
    Map<String, List<String>>? headers,
  }) {
    checkActive();
    if (origin != CacheSource.revalidated &&
        (!usable(candidate) ||
            origin == CacheSource.cache &&
                policy == CachePolicy.cacheFirst &&
                !fresh(candidate))) {
      throw const CacheMissException();
    }
    info = source(origin, stale: !fresh(candidate));
    final response = Response<Object?>(
      data: candidate.decodePayload(),
      statusCode: candidate.statusCode,
      headers: Headers.fromMap({
        ...?headers,
        if (headers == null) ...candidate.headers,
        'age': ['${currentAge(candidate).inSeconds.clamp(0, 2147483648)}'],
      }),
      requestOptions: base,
    );
    final accepted = base.validateStatus(candidate.statusCode);
    checkActive();
    if (!accepted) {
      throw runtime.errorMapper.map(
        DioException.badResponse(
          statusCode: candidate.statusCode,
          requestOptions: base,
          response: response,
        ),
        StackTrace.current,
      );
    }
    return response;
  }

  Future<Response<Object?>> run(
    Future<Response<Object?>> Function() network,
  ) async {
    checkActive();
    if (policy == CachePolicy.cacheOnly) {
      if (entry == null || !usable(entry!) || !await currentRevision()) {
        throw const CacheMissException();
      }
      return fromEntry(entry!, CacheSource.cache);
    }
    if (policy == CachePolicy.cacheFirst &&
        entry != null &&
        fresh(entry!) &&
        await currentRevision() &&
        fresh(entry!)) {
      return fromEntry(entry!, CacheSource.cache);
    }
    if (requestControl.directives.containsKey('only-if-cached')) {
      throw const CacheMissException();
    }
    final previousStatus = base.validateStatus;
    base.validateStatus = (status) => status == 304 || previousStatus(status);
    final sentAt = now();
    final candidate = entry;
    var conditional = false;
    if (candidate != null) {
      final etag = singleHeader(candidate.headers, 'etag');
      final modified = singleHeader(candidate.headers, 'last-modified');
      if (validEtag(etag)) {
        base.headers['If-None-Match'] = etag;
        conditional = true;
      } else if (cacheHttpDate(modified, sentAt) != null) {
        base.headers['If-Modified-Since'] = modified;
        conditional = true;
      }
      if (conditional) event(CacheEventKind.revalidation);
    }
    base.followRedirects = false;
    Response<Object?> response;
    try {
      response = await network();
    } catch (error) {
      // Expiration intentionally changes generation while returning its primary
      // auth failure. Preserve that outcome; no cache delivery is attempted.
      if (error is AuthenticationException) rethrow;
      checkActive();
      if ((settings.offlineFallback ?? config.offlineFallback) &&
          eligibleOfflineFailure(error) &&
          candidate != null &&
          usable(candidate) &&
          await currentRevision()) {
        event(CacheEventKind.offlineFallback);
        return fromEntry(candidate, CacheSource.offline);
      }
      rethrow;
    }
    checkActive();
    observedAuthorization = _header(
      response.requestOptions.headers,
      'authorization',
    );
    if (!matchesHeaders(response.requestOptions.headers) ||
        response.requestOptions.method != context.method ||
        response.requestOptions.uri.replace(fragment: '') !=
            context.uri.replace(fragment: '') ||
        response.redirects.isNotEmpty) {
      if (response.statusCode == 304) throw const CacheValidationException();
      info = source(CacheSource.network);
      return response;
    }
    if (response.statusCode == 304) {
      if (candidate == null || !conditional || !await currentRevision()) {
        throw const CacheValidationException();
      }
      final actualHeaders = response.requestOptions.headers;
      if (_header(actualHeaders, 'if-none-match') !=
              _header(base.headers, 'if-none-match') ||
          _header(actualHeaders, 'if-modified-since') !=
              _header(base.headers, 'if-modified-since')) {
        throw const CacheValidationException();
      }
      final updated = lowerHeaders(response.headers.map);
      // A validation failure is different from a valid response that forbids
      // storing the representation (for example no-store).
      final control = CacheControl.parse(updated['cache-control']?.join(','));
      if (control.invalid ||
          control.unsupported ||
          updated['vary']
                  ?.join(',')
                  .split(',')
                  .any(
                    (name) =>
                        name.trim() == '*' ||
                        sensitiveCacheName(name) ||
                        !RegExp(r'^[a-zA-Z0-9!#$%&\x27*+.^_`|~-]+$')
                            .hasMatch(name.trim()),
                  ) ==
              true ||
          updated.containsKey('etag') &&
              !validEtag(singleHeader(updated, 'etag')) ||
          updated.containsKey('age') &&
              CacheControl.seconds(singleHeader(updated, 'age')) == null ||
          ['date', 'expires', 'last-modified'].any(
            (name) =>
                updated.containsKey(name) &&
                cacheHttpDate(singleHeader(updated, name), now()) == null,
          )) {
        throw const CacheValidationException();
      }
      final etag = singleHeader(updated, 'etag');
      final oldTag = singleHeader(candidate.headers, 'etag');
      if (etag != null &&
          (!validEtag(etag) ||
              oldTag == null ||
              stripWeak(etag) != stripWeak(oldTag))) {
        throw const CacheValidationException();
      }
      if (!validEtag(oldTag) &&
          updated.containsKey('last-modified') &&
          singleHeader(updated, 'last-modified') !=
              singleHeader(candidate.headers, 'last-modified')) {
        throw const CacheValidationException();
      }
      final merged = <String, List<String>>{...candidate.headers, ...updated};
      // Age/Date omitted by a 304 must not carry old age into new validation.
      if (!updated.containsKey('age')) merged.remove('age');
      if (!updated.containsKey('date')) merged.remove('date');
      pending = create(
        candidate.decodePayload(),
        merged,
        sentAt,
        response.statusCode == 304 ? 200 : response.statusCode!,
      );
      if (pending == null) {
        final removed = await _evictCandidate();
        checkActive();
        if (!removed || !await currentRevision()) {
          throw const CacheValidationException();
        }
      }
      checkActive();
      final result = fromEntry(
        pending ?? candidate,
        CacheSource.revalidated,
        headers: merged,
      );
      // A newly validated representation is not an offline stale response.
      info = source(CacheSource.revalidated);
      return result;
    }
    info = source(CacheSource.network);
    if (response.statusCode == 200) {
      pending = create(
        response.data,
        lowerHeaders(response.headers.map),
        sentAt,
        200,
      );
      if (pending == null && candidate != null) {
        await _evictCandidate();
      }
    }
    checkActive();
    return response;
  }

  CacheEntry? create(
    Object? body,
    Map<String, List<String>> headers,
    DateTime sentAt,
    int status,
  ) {
    now();
    if (!runtime.clockReliable) return null;
    if (headers.containsKey('set-cookie') ||
        headers.keys.any((h) => sensitiveCacheName(h)) ||
        headers.values
            .expand((v) => v)
            .any(
              (value) => credentials.any(
                (secret) => secret.isNotEmpty && value.contains(secret),
              ),
            ) ||
        !safePayload(body, credentials) ||
        !config.eligibility.allowsResponse(context, body)) {
      return null;
    }
    final vary =
        headers['vary']
            ?.join(',')
            .split(',')
            .map((h) => h.trim().toLowerCase())
            .toList() ??
        <String>[];
    if (vary.any(
      (h) =>
          h == '*' ||
          sensitiveCacheName(h) ||
          h == correlationHeader?.toLowerCase() ||
          {'cache-control', 'pragma'}.contains(h) ||
          !RegExp(r'^[a-z0-9!#$%&\x27*+.^_`|~-]+$').hasMatch(h),
    )) {
      return null;
    }
    final etag = singleHeader(headers, 'etag');
    if (headers.containsKey('etag') && !validEtag(etag)) return null;
    if (headers.containsKey('last-modified') &&
        cacheHttpDate(singleHeader(headers, 'last-modified'), now()) == null) {
      return null;
    }
    final freshness = cacheFreshness(
      headers: headers,
      sentAt: sentAt,
      receivedAt: now(),
      ttl: config.defaultTtl,
      ttlLimit: settings.ttl,
    );
    if (freshness == null) return null;
    final cc = CacheControl.parse(headers['cache-control']?.join(','));
    final CachePayloadType type;
    final String serialized;
    try {
      if (body == null) {
        type = CachePayloadType.empty;
        serialized = '';
      } else if (body is Uint8List ||
          base.responseType == ResponseType.bytes && body is List<int>) {
        type = CachePayloadType.bytes;
        serialized = base64Encode(body as List<int>);
      } else if (body is String && base.responseType == ResponseType.plain) {
        type = CachePayloadType.text;
        serialized = body;
      } else {
        type = CachePayloadType.json;
        serialized = jsonEncode(body);
      }
    } catch (_) {
      return null;
    }
    final entry = CacheEntry(
      key: key,
      resourceKey: resourceKey,
      scope: context.scope,
      payload: serialized,
      payloadType: type,
      statusCode: status,
      headers: {
        for (final e in headers.entries)
          if (cacheHeaderNames.contains(e.key)) e.key: e.value,
      },
      storedAt: now(),
      freshUntil: freshness.$1,
      initialAge: freshness.$2,
      noCache: cc.noCache,
      mustRevalidate: cc.mustRevalidate,
      vary: vary,
    );
    return entry.sizeBytes <= config.maxEntryBytes ? entry : null;
  }

  bool matchesHeaders(Map<String, Object?> headers) {
    final actual = <String, String>{};
    for (final entry in headers.entries) {
      final name = entry.key.toLowerCase();
      if (sensitiveCacheName(name) && name != 'authorization') return false;
      if (name == 'authorization') {
        if (credentials.isEmpty) return false;
        continue;
      }
      if (name == correlationHeader?.toLowerCase() ||
          {
            'if-none-match',
            'if-modified-since',
            'cache-control',
            'pragma',
          }.contains(name)) {
        continue;
      }
      actual[name] = entry.value?.toString() ?? '';
    }
    return actual.length == context.headers.length &&
        actual.entries.every(
          (entry) => context.headers[entry.key] == entry.value,
        );
  }

  // Fence cached data after status callbacks and before application decoding.
  Future<void> checkDelivery() async {
    checkActive();
    if (info?.source == CacheSource.revalidated && !await currentRevision()) {
      throw const CacheValidationException();
    }
    if (info?.source == CacheSource.cache ||
        info?.source == CacheSource.offline) {
      if (!await currentRevision() ||
          entry == null ||
          !usable(entry!) ||
          info?.source == CacheSource.cache &&
              policy == CachePolicy.cacheFirst &&
              !fresh(entry!)) {
        throw const CacheMissException();
      }
      info = source(info!.source, stale: !fresh(entry!));
    }
    checkActive();
  }

  Future<void> commit() async {
    await checkDelivery();
    if (pending != null &&
        observedAuthorization != null &&
        !credentials.any(
          (token) =>
              observedAuthorization!.substring(
                observedAuthorization!.indexOf(' ') + 1,
              ) ==
              token,
        )) {
      if (info?.fromCache ?? false) throw const CacheValidationException();
      pending = null;
    }
    if (pending != null &&
        (!safePayload(pending!.decodePayload(), credentials) ||
            pending!.headers.values
                .expand((v) => v)
                .any(
                  (value) => credentials.any(
                    (secret) => secret.isNotEmpty && value.contains(secret),
                  ),
                ))) {
      await _evictCandidate();
      pending = null;
      checkActive();
      if (info?.fromCache ?? false) throw const CacheValidationException();
    }
    if (pending == null || !storageUsable || !runtime.writable) return;
    final wrote = await storage(
      () => runtime.store.write(
        pending!,
        expectedRevision: revision,
        expectedEntryId: _expectedEntryId,
        isValid: _canPublish,
      ),
    );
    checkActive();
    if (info?.source == CacheSource.revalidated && !await currentRevision()) {
      throw const CacheValidationException();
    }
    if (wrote == true) event(CacheEventKind.write, status: pending!.statusCode);
  }
}

Map<String, List<String>> lowerHeaders(Map<String, List<String>> headers) {
  final result = <String, List<String>>{};
  for (final entry in headers.entries) {
    result.putIfAbsent(entry.key.toLowerCase(), () => []).addAll(entry.value);
  }
  return result;
}

String? singleHeader(Map<String, List<String>> headers, String name) =>
    headers[name]?.length == 1 ? headers[name]!.single : null;
bool validEtag(String? value) =>
    value != null && RegExp(r'^(W/)?"[\x21\x23-\x7e]*"$').hasMatch(value);
String stripWeak(String value) =>
    value.startsWith('W/') ? value.substring(2) : value;
bool eligibleOfflineFailure(Object error) =>
    error is ConnectionException ||
    error is ConnectionTimeoutException ||
    error is SendTimeoutException ||
    error is ReceiveTimeoutException;

// JSON-compatible only, bounded depth; known credentials and credential fields
// are never admitted. Arbitrary secrets in otherwise ordinary data remain a
// consumer eligibility/storage-protection responsibility.
bool safePayload(Object? value, List<String> credentials, [int depth = 0]) {
  if (depth > 64) return false;
  if (value == null || value is bool) return true;
  if (value is num) return value.isFinite;
  if (value is String) {
    return !credentials.any(
      (secret) => secret.isNotEmpty && value.contains(secret),
    );
  }
  if (value is Uint8List) {
    return safePayload(
      utf8.decode(value, allowMalformed: true),
      credentials,
      depth + 1,
    );
  }
  if (value is List) {
    return value.every((v) => safePayload(v, credentials, depth + 1));
  }
  if (value is Map) {
    return value.entries.every(
      (e) =>
          e.key is String &&
          !sensitiveCacheName(e.key as String) &&
          safePayload(e.value, credentials, depth + 1),
    );
  }
  return false;
}
