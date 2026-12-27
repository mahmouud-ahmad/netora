import 'dart:io';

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
    try {
      if (!overwrite && await target.exists()) {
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
        partialPolicy,
        offset > 0,
      );
    } catch (_) {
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

final class _FileSession implements TransferWriteSession {
  _FileSession(
    this.owner,
    this.staged,
    this.directory,
    this.handle,
    this.overwrite,
    this.policy,
    this.resuming,
  );
  final _FileDestination owner;
  final File staged;
  final Directory directory;
  RandomAccessFile? handle;
  final bool overwrite;
  final PartialDownloadPolicy policy;
  final bool resuming;
  bool _finished = false, _published = false;
  File? _backup;
  @override
  Future<void> write(List<int> bytes) =>
      transferIo(TransferFailure.destination, () async {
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
    await handle?.flush();
    yield* staged.openRead();
  }

  @override
  Future<void> commit(void Function() checkActive) =>
      transferIo(TransferFailure.destination, () async {
        await _close();
        checkActive();
        if (await owner.target.exists()) {
          if (!overwrite) {
            throw const TransferException(TransferFailure.destination);
          }
          _backup = await owner.target.rename(
            '${directory.path}${Platform.pathSeparator}backup',
          );
        }
        try {
          checkActive();
          await staged.rename(owner.target.path);
          _published = true;
          checkActive();
          // Publication is the commit point. Cleanup is still awaited.
          _finished = true;
          if (resuming && await owner.partial.exists()) {
            await owner.partial.delete();
          }
          await directory.delete(recursive: true);
        } catch (_) {
          if (_published && await owner.target.exists()) {
            await owner.target.delete();
          }
          if (_backup != null && await _backup!.exists()) {
            await _backup!.rename(owner.target.path);
          }
          _published = false;
          _finished = false;
          rethrow;
        } finally {
          if (_finished) _activePaths.removeAll(owner._keys);
        }
      });
  @override
  Future<void> abort() => transferIo(TransferFailure.destination, () async {
    if (_finished) return;
    try {
      try {
        await _close();
        if (policy == PartialDownloadPolicy.preserve && await staged.exists()) {
          if (!resuming && !overwrite && await owner.partial.exists()) {
            throw const TransferException(TransferFailure.destination);
          }
          await staged.rename(owner.partial.path);
        }
      } finally {
        if (await directory.exists()) await directory.delete(recursive: true);
      }
    } finally {
      _activePaths.removeAll(owner._keys);
      _finished = true;
    }
  });
}
