import 'dart:io';

import 'file_publication.dart';
import 'write_session.dart';
import 'transfer_errors.dart';

Future<int?> sourceLength(String path) =>
    transferIo(TransferFailure.source, () => File(path).length());
Stream<List<int>> sourceRead(String path) => File(path).openRead();
OpenFileSession fileDestination(String path, String? partialPath) =>
    _FileDestination(path, partialPath ?? '$path.part').begin;

final Set<String> _activePaths = {};

final class _FileDestination {
  _FileDestination(String path, String partial)
    : target = File(File(path).absolute.uri.normalizePath().toFilePath()),
      partial = File(File(partial).absolute.uri.normalizePath().toFilePath()) {
    if (path.isEmpty ||
        partial.isEmpty ||
        path.contains('\u0000') ||
        partial.contains('\u0000') ||
        _keys.length != 2) {
      throw ArgumentError('Invalid destination path');
    }
  }
  final File target, partial;
  Set<String> get _keys => {
    for (final path in [target.path, partial.path])
      Platform.isWindows ? path.toLowerCase() : path,
  };
  Future<TransferWriteSession> begin({
    required int offset,
    required bool overwrite,
    required PartialDownloadPolicy partialPolicy,
  }) => transferIo(TransferFailure.destination, () async {
    if (_keys.any(_activePaths.contains)) {
      throw const TransferException(TransferFailure.destination);
    }
    _activePaths.addAll(_keys);
    Directory? temporary;
    FileWitness? original;
    try {
      final existed = await target.exists();
      if (existed && !overwrite) {
        throw const TransferException(TransferFailure.destination);
      }
      if (offset == 0 &&
          !overwrite &&
          partialPolicy == PartialDownloadPolicy.preserve &&
          await FileSystemEntity.type(partial.path, followLinks: false) !=
              FileSystemEntityType.notFound) {
        throw const TransferException(TransferFailure.destination);
      }
      if (offset > 0 &&
          (!await partial.exists() || await partial.length() != offset)) {
        throw const TransferException(TransferFailure.resume);
      }
      temporary = await target.parent.createTemp('.network-transfer-');
      if (existed) {
        original = await FileWitness.capture(
          target,
          originalDirectory: temporary,
        );
      }
      final staged = File('${temporary.path}${Platform.pathSeparator}content');
      if (offset > 0) await partial.copy(staged.path);
      final handle = await staged.open(
        mode: offset > 0 ? FileMode.append : FileMode.write,
      );
      return _FileSession(
        this,
        staged,
        temporary,
        handle,
        overwrite,
        original,
        partialPolicy,
        offset > 0,
      );
    } catch (_) {
      original?.release();
      try {
        if (temporary != null && await temporary.exists()) {
          await temporary.delete(recursive: true);
        }
      } finally {
        _activePaths.removeAll(_keys);
      }
      rethrow;
    }
  });
}

enum _FileState { open, committing, needsAbort, finished }

final class _FileSession implements StagedWriteSession {
  _FileSession(
    this.owner,
    this.staged,
    this.directory,
    this.handle,
    this.overwrite,
    this.original,
    this.policy,
    this.resuming,
  );
  final _FileDestination owner;
  final File staged;
  final Directory directory;
  RandomAccessFile? handle;
  final bool overwrite;
  final FileWitness? original;
  final PartialDownloadPolicy policy;
  final bool resuming;
  var _state = _FileState.open;

  void _checkOpen() {
    if (_state != _FileState.open) throw StateError('Inactive file session');
  }

  @override
  Future<void> write(List<int> bytes) =>
      transferIo(TransferFailure.destination, () async {
        _checkOpen();
        await handle!.writeFrom(bytes);
      });
  Future<void> _close() async {
    final h = handle;
    if (h != null) {
      handle = null;
      try {
        await h.flush();
      } finally {
        await h.close();
      }
    }
  }

  @override
  Stream<List<int>> openRead() async* {
    _checkOpen();
    await handle?.flush();
    yield* staged.openRead();
  }

  void _finish() {
    original?.release();
    _state = _FileState.finished;
    _activePaths.removeAll(owner._keys);
  }

  Future<void> _requireVacantTarget({File? restoring}) async {
    if (await FileSystemEntity.type(owner.target.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw FileSystemException(
        restoring == null
            ? 'Destination already occupied'
            : 'Destination occupied during restoration. Backup retained',
        restoring?.path ?? owner.target.path,
      );
    }
  }

  Future<void> _restore(File backup) async {
    await _requireVacantTarget(restoring: backup);
    // Keep recovery preparation inside the private directory. Only the
    // no-replace operation may cross into the shared namespace.
    final restoring = await backup.rename(
      '${directory.path}${Platform.pathSeparator}restoring',
    );
    try {
      installVacant(restoring, owner.target.path);
    } on FileSystemException catch (error) {
      try {
        installVacant(restoring, backup.path);
      } on FileSystemException {
        throw FileSystemException(
          'Restoration refused. Recovery file retained',
          restoring.path,
          error.osError,
        );
      }
      throw FileSystemException(
        'Restoration refused. Backup retained',
        backup.path,
      );
    }
  }

  Future<void> _publish(
    void Function() checkActive,
    File? backup,
    FileWitness witness,
  ) async {
    var published = false;
    try {
      if (backup != null) await original!.verify(backup);
      checkActive();
      await _requireVacantTarget();
      installVacant(staged, owner.target.path, keepSource: true);
      published = true;
      checkActive();
    } catch (primary, trace) {
      try {
        if (published) {
          try {
            await witness.withdraw(owner.target);
          } on FileSystemException catch (error) {
            // A writer may have moved the publication away without
            // replacing it. Only a no-replace restore is safe in that case.
            if (await FileSystemEntity.type(
                  owner.target.path,
                  followLinks: false,
                ) !=
                FileSystemEntityType.notFound) {
              throw FileSystemException(
                error.message,
                backup?.path ?? owner.target.path,
                error.osError,
              );
            }
          } finally {
            witness.release();
            if (!Platform.isWindows) await staged.delete();
          }
        }
        if (backup != null) await _restore(backup);
      } catch (rollback) {
        // The staging directory may hold the only surviving original.
        // End the session before the caller's finally can abort it.
        final failures = <Object>[rollback];
        try {
          await original?.unlinkOriginal();
          if (!published && await staged.exists()) await staged.delete();
          // A conflict without an original has no backup to retain. Never
          // recursively delete unexpected entries, including displaced files.
          if (backup == null) await directory.delete();
        } catch (cleanup) {
          failures.add(cleanup);
        } finally {
          _finish();
        }
        throw TransferException(
          TransferFailure.destination,
          cause: TransferCleanupException(
            primaryFailure: primary,
            cleanupFailures: failures,
            trace: trace,
          ),
          stackTrace: trace,
        );
      }
      rethrow;
    }
  }

  @override
  Future<void> commit(void Function() checkActive) =>
      transferIo(TransferFailure.destination, () async {
        _checkOpen();
        _state = _FileState.committing;
        try {
          await _close();
          final witness = await FileWitness.capture(staged);
          File? backup;
          try {
            checkActive();
            if (original != null) {
              await original!.verify(owner.target);
              backup = await owner.target.rename(
                '${directory.path}${Platform.pathSeparator}backup',
              );
            }
            await _publish(checkActive, backup, witness);
          } finally {
            witness.release();
          }
          // Publication is final. A cleanup failure must never undo it.
          try {
            if (!Platform.isWindows) await staged.delete();
            if (resuming && await owner.partial.exists()) {
              await owner.partial.delete();
            }
            if (backup != null) {
              if (Platform.isWindows) {
                await original!.verify(backup, remove: true);
                original!.release();
              } else {
                if (!await original!.retireBackup(backup)) {
                  // Publication succeeded. Leave the live inode reachable
                  // under its private recovery name for reconciliation.
                  return;
                }
              }
            }
            await directory.delete();
          } catch (cleanup, trace) {
            throw TransferCleanupException(
              primaryFailure: null,
              cleanupFailures: [cleanup],
              trace: trace,
            );
          } finally {
            _finish();
          }
        } finally {
          // A failed commit with successful rollback still needs abort.
          if (_state == _FileState.committing) _state = _FileState.needsAbort;
        }
      });
  @override
  Future<void> abort({bool discard = false}) =>
      transferIo(TransferFailure.destination, () async {
        if (_state == _FileState.finished) return;
        if (_state == _FileState.committing) {
          throw StateError('Commit in progress');
        }
        _state = _FileState.finished;
        try {
          try {
            await _close();
            if (!discard &&
                policy == PartialDownloadPolicy.preserve &&
                await staged.exists()) {
              if (!resuming && !overwrite && await owner.partial.exists()) {
                throw const TransferException(TransferFailure.destination);
              }
              await staged.rename(owner.partial.path);
            }
          } finally {
            // Never recursively delete a directory that could contain a backup.
            await original?.unlinkOriginal();
            if (await staged.exists()) await staged.delete();
            if (await directory.exists()) await directory.delete();
          }
        } finally {
          _finish();
        }
      });
}
