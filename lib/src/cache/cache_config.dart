import 'dart:async';

import '../errors.dart';
import '../observability/events.dart';
import 'cache_key.dart';
import 'cache_store.dart';

enum CachePolicy {
  networkOnly,
  cacheOnly,
  cacheFirst,
  networkFirst,
  refresh,
  noStore,
}

enum CacheSource { network, cache, revalidated, offline }

enum CacheEventKind {
  hit,
  miss,
  write,
  expiration,
  revalidation,
  invalidation,
  offlineFallback,
  storageFailure,
}

const cacheRequestSettingsKey = 'reusable_network.cache.settings';

final class CacheRequestSettings {
  CacheRequestSettings({
    this.policy,
    this.ttl,
    this.offlineFallback,
    this.allowStale,
  }) {
    if (ttl?.isNegative ?? false) throw ArgumentError('Negative cache TTL');
  }
  final CachePolicy? policy;
  final Duration? ttl;
  final bool? offlineFallback, allowStale;
}

// Only counts/status/timing are emitted. Keys, scopes, URLs and bodies are absent.
final class CacheEvent {
  const CacheEvent(this.kind, {this.duration = Duration.zero, this.statusCode});
  final CacheEventKind kind;
  final Duration duration;
  final int? statusCode;
  Map<String, Object?> toDiagnostics() => {
    'kind': kind.name,
    'durationUs': duration.inMicroseconds,
    'statusCode': statusCode,
  };
  @override
  String toString() => toDiagnostics().toString();
}

final class CacheObservabilityConfig {
  const CacheObservabilityConfig({
    this.enableLogging = false,
    this.enableMetrics = false,
    this.logger,
    this.metricsObserver,
  });
  final bool enableLogging, enableMetrics;
  final FutureOr<void> Function(CacheEvent)? logger, metricsObserver;
  void emit(CacheEvent event) {
    if (enableLogging) deliverSafe(logger, event);
    if (enableMetrics) deliverSafe(metricsObserver, event);
  }
}

// Payload admission may only narrow mandatory safety restrictions.
abstract class CacheEligibilityPolicy {
  const CacheEligibilityPolicy();
  bool allowsRequest(CacheKeyContext request) => true;
  bool allowsResponse(CacheKeyContext request, Object? payload) => true;
}

final class DefaultCacheEligibilityPolicy extends CacheEligibilityPolicy {
  const DefaultCacheEligibilityPolicy();
}

final class CacheConfig {
  CacheConfig({
    this.enabled = false,
    this.policy = CachePolicy.cacheFirst,
    this.defaultTtl = const Duration(minutes: 5),
    this.maxEntries = 100,
    this.maxBytes = 8 * 1024 * 1024,
    this.maxEntryBytes = 1024 * 1024,
    this.store,
    CacheKeyStrategy? keyStrategy,
    CacheScopeStrategy? scopeStrategy,
    this.eligibility = const DefaultCacheEligibilityPolicy(),
    this.offlineFallback = false,
    this.allowStale = false,
    this.maxStale = const Duration(hours: 1),
    this.failOnStorageError = false,
    this.redirectControlSupported = !const bool.fromEnvironment(
      'dart.library.js_interop',
    ),
    this.observability = const CacheObservabilityConfig(),
    DateTime Function()? clock,
  }) : keyStrategy = keyStrategy ?? HmacCacheKeyStrategy(),
       scopeStrategy = scopeStrategy ?? SessionCacheScopeStrategy(),
       clock = clock ?? DateTime.now {
    if (defaultTtl.isNegative ||
        maxStale.isNegative ||
        maxEntries <= 0 ||
        maxBytes <= 0 ||
        maxEntryBytes <= 0 ||
        maxEntryBytes > maxBytes) {
      throw ArgumentError('Invalid cache capacity or duration');
    }
  }
  final bool enabled,
      offlineFallback,
      allowStale,
      failOnStorageError,
      redirectControlSupported;
  final CachePolicy policy;
  final Duration defaultTtl, maxStale;
  final int maxEntries, maxBytes, maxEntryBytes;
  final CacheStore? store;
  final CacheKeyStrategy keyStrategy;
  final CacheScopeStrategy scopeStrategy;
  final CacheEligibilityPolicy eligibility;
  final CacheObservabilityConfig observability;
  final DateTime Function() clock;
}

final class CacheResponseInfo {
  const CacheResponseInfo({
    required this.source,
    this.isStale = false,
    this.entryKey,
    this.resourceKey,
    this.scope,
  });
  final CacheSource source;
  final bool isStale;

  // Opaque identifiers for explicit invalidation. Do not use as log dimensions.
  final String? entryKey, resourceKey, scope;
  bool get fromCache => source != CacheSource.network;
  @override
  String toString() => 'CacheResponseInfo(${source.name}, stale: $isStale)';
}

final class CacheMissException extends NetworkException {
  const CacheMissException() : super('No usable cached response');
}

final class CacheValidationException extends NetworkException {
  const CacheValidationException() : super('Cache validation failed');
}

final class CacheStorageException extends NetworkException {
  const CacheStorageException({super.cause, super.stackTrace})
    : super('Cache storage failed');
}
