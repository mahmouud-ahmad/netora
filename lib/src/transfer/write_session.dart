enum PartialDownloadPolicy { delete, preserve }

// Custom sessions must check immediately before publication and roll back on
// commit failure. Caller-owned writers cannot promise rollback/durable storage.
abstract interface class TransferWriteSession {
  Future<void> write(List<int> bytes);
  Stream<List<int>> openRead();
  Future<void> commit(void Function() checkActive);
  Future<void> abort();
}

typedef OpenFileSession = Future<TransferWriteSession> Function({
  required int offset,
  required bool overwrite,
  required PartialDownloadPolicy partialPolicy,
});
