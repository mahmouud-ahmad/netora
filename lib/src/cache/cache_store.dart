import 'cache_entry.dart';

// Atomic entries and invalidation revision. Consumers own supplied stores.
// write must compare revision and expectedEntryId (null means absent), AND
// check isValid immediately at publication,
// after every asynchronous preparation step. Invalid writes return false.
// Persistent adapters must serialize versioned entries, protect files/databases,
// and coordinate revisions across all clients/isolate/process users of the store.
// Every successful delete, invalidation, clear or prune call increments revision
// by exactly one, even if nothing matched. Writes retain the current revision.
// This lets validation distinguish its own deletion from another invalidation.
abstract interface class CacheStore {
  Future<int> revision();
  Future<CacheEntry?> read(String key);
  Future<bool> write(
    CacheEntry entry, {
    required int expectedRevision,
    required String? expectedEntryId,
    required bool Function() isValid,
  });
  Future<void> delete(String key);
  Future<void> invalidateResource(String resourceKey);
  Future<void> invalidateScope(String scope);
  Future<void> clear();
  Future<void> pruneExpired(DateTime now);
}
