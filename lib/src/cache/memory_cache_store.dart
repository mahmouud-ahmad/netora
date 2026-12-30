import 'cache_entry.dart';
import 'cache_store.dart';

// Internal response eviction. Compare and remove in the same isolate turn,
// without touching LRU order or advancing the revision on a conflict.
bool removeMatchingMemoryEntry(
  MemoryCacheStore store,
  String key,
  int revision,
  String validationId,
) {
  if (store._revision != revision ||
      store._entries[key]?.validationId != validationId) {
    return false;
  }
  store._revision++;
  store._remove(key);
  return true;
}

// In-isolate atomic operations; serialized payloads and immutable metadata.
// Expired entries remain bounded for optional fallback until explicitly pruned.
final class MemoryCacheStore implements CacheStore {
  MemoryCacheStore({this.maxEntries = 100, this.maxBytes = 8 * 1024 * 1024}) {
    if (maxEntries <= 0 || maxBytes <= 0) {
      throw ArgumentError('Invalid cache capacity');
    }
  }
  final int maxEntries, maxBytes;
  final Map<String, CacheEntry> _entries = {};
  int _revision = 0, _bytes = 0;
  int get length => _entries.length;
  int get bytesUsed => _bytes;
  @override
  Future<int> revision() async => _revision;
  @override
  Future<CacheEntry?> read(String key) async {
    final entry = _entries.remove(key);
    if (entry != null) _entries[key] = entry;
    return entry;
  }

  @override
  Future<bool> write(
    CacheEntry entry, {
    required int expectedRevision,
    required String? expectedEntryId,
    required bool Function() isValid,
  }) async {
    final size = entry.sizeBytes;
    if (size > maxBytes ||
        expectedRevision != _revision ||
        _entries[entry.key]?.validationId != expectedEntryId ||
        !isValid()) {
      return false;
    }
    _remove(entry.key);
    _entries[entry.key] = entry;
    _bytes += size;
    while (_entries.length > maxEntries || _bytes > maxBytes) {
      _remove(_entries.keys.first);
    }
    return true;
  }

  void _remove(String key) {
    final old = _entries.remove(key);
    if (old != null) _bytes -= old.sizeBytes;
  }

  void _invalidate(bool Function(CacheEntry) predicate) {
    _revision++;
    for (final key in _entries.keys.toList()) {
      if (predicate(_entries[key]!)) _remove(key);
    }
  }

  @override
  Future<void> delete(String key) async {
    _revision++;
    _remove(key);
  }

  @override
  Future<void> invalidateResource(String resourceKey) async =>
      _invalidate((e) => e.resourceKey == resourceKey);
  @override
  Future<void> invalidateScope(String scope) async =>
      _invalidate((e) => e.scope == scope);
  @override
  Future<void> clear() async {
    _revision++;
    _entries.clear();
    _bytes = 0;
  }

  @override
  Future<void> pruneExpired(DateTime now) async =>
      _invalidate((e) => !now.isBefore(e.freshUntil));
}
