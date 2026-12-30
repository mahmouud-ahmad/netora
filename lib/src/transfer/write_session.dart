enum PartialDownloadPolicy { delete, preserve }

// Custom sessions must check immediately before publication and roll back on
// commit failure. Caller-owned writers cannot promise rollback/durable storage.
abstract interface class TransferWriteSession {
  Future<void> write(List<int> bytes);
  Stream<List<int>> openRead();
  Future<void> commit(void Function() checkActive);
  Future<void> abort();
}

// Internal capability of built-in destinations. A rejected representation
// must not replace a trusted prefix, even when interruptions are resumable.
abstract interface class StagedWriteSession implements TransferWriteSession {
  @override
  Future<void> abort({bool discard = false});
}

typedef OpenFileSession = Future<TransferWriteSession> Function({
  required int offset,
  required bool overwrite,
  required PartialDownloadPolicy partialPolicy,
});
