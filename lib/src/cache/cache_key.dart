import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../observability/events.dart';

final class CacheKeyContext {
  CacheKeyContext({
    required this.method,
    required this.uri,
    required this.scope,
    required Map<String, String> headers,
    required this.representation,
  }) : headers = Map.unmodifiable(headers);
  final String method, scope, representation;
  final Uri uri;
  final Map<String, String> headers;
  @override
  String toString() => 'CacheKeyContext(redacted)';
}

// Custom material is keyed again and combined with mandatory scope, method,
// destination, representation and header distinctions by the runtime.
abstract interface class CacheKeyStrategy {
  String keyFor(CacheKeyContext context, {required bool resourceOnly});
}

// Random default secret makes old persistent entries unreachable after restart.
// A persistent adapter can use a securely retained >=32-byte secret explicitly.
final class HmacCacheKeyStrategy implements CacheKeyStrategy {
  HmacCacheKeyStrategy({List<int>? secret})
    : _secret = List.unmodifiable(
        secret ?? List.generate(32, (_) => Random.secure().nextInt(256)),
      ) {
    if (_secret.length < 32 || _secret.any((b) => b < 0 || b > 255)) {
      throw ArgumentError('Invalid cache key secret');
    }
  }
  final List<int> _secret;
  String _digest(Object value) =>
      Hmac(sha256, _secret).convert(utf8.encode(jsonEncode(value))).toString();
  String protectScope(String scope) => _digest(['scope-v1', scope]);
  @override
  String keyFor(CacheKeyContext context, {required bool resourceOnly}) {
    final headers = context.headers.keys.toList()..sort();
    // Preserve query ordering and multiplicity: servers can distinguish both.
    final uri = context.uri.replace(fragment: '').toString();
    return _digest([
      'key-v1',
      context.scope,
      context.method,
      uri,
      if (!resourceOnly) context.representation,
      if (!resourceOnly)
        [
          for (final h in headers) [h, context.headers[h]],
        ],
    ]);
  }

  @override
  String toString() => 'HmacCacheKeyStrategy(redacted)';
}

final class CacheScopeContext {
  const CacheScopeContext({
    required this.sessionIdentity,
    required this.generation,
    required this.authenticated,
  });
  final Object? sessionIdentity;
  final int? generation;
  final bool authenticated;
  @override
  String toString() => 'CacheScopeContext(redacted)';
}

abstract interface class CacheScopeStrategy {
  String scopeFor(CacheScopeContext context);
}

// Instance/session identities never rely on access tokens or generation alone.
final class SessionCacheScopeStrategy implements CacheScopeStrategy {
  final _sessions = Expando<String>();
  final String _guest = generateCorrelationId();
  @override
  String scopeFor(CacheScopeContext context) {
    final session = context.sessionIdentity;
    final identity = session == null
        ? _guest
        : (_sessions[session] ??= generateCorrelationId());
    return '$identity:${context.generation}:${context.authenticated}';
  }
}

// Consumer must supply a tenant/account namespace proven safe across restarts.
// Generation and authentication class are always appended by this strategy.
final class PersistentCacheScopeStrategy implements CacheScopeStrategy {
  PersistentCacheScopeStrategy(this.identifier);
  final String Function(CacheScopeContext) identifier;
  @override
  String scopeFor(CacheScopeContext context) {
    final id = identifier(context);
    if (id.isEmpty) throw ArgumentError('Empty persistent cache scope');
    return '$id:${context.generation}:${context.authenticated}';
  }
}
