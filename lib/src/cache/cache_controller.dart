import 'cache_config.dart';
import 'cache_store.dart';
import '../observability/events.dart';

// Opaque identifiers include scope. Only clear explicitly affects all scopes.
final class CacheController {
  CacheController(this.store, [this._onEvent]);
  final CacheStore store;
  final void Function(CacheEvent)? _onEvent;
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      deliverSafe(_onEvent, const CacheEvent(CacheEventKind.invalidation));
    } catch (error, trace) {
      deliverSafe(_onEvent, const CacheEvent(CacheEventKind.storageFailure));
      throw CacheStorageException(cause: error, stackTrace: trace);
    }
  }

  Future<void> invalidateEntry(String opaqueKey) =>
      _run(() => store.delete(opaqueKey));
  Future<void> invalidateResource(String opaqueResourceKey) =>
      _run(() => store.invalidateResource(opaqueResourceKey));
  Future<void> invalidateScope(String opaqueScope) =>
      _run(() => store.invalidateScope(opaqueScope));
  Future<void> clear() => _run(store.clear);
  Future<void> pruneExpired(DateTime now) =>
      _run(() => store.pruneExpired(now));
}
