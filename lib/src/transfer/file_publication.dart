import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';

import 'private_read_lease.dart';

// Only private, same-filesystem sources may be installed this way.
// Destination existence checks are diagnostic. The move itself decides.
void installVacant(File source, String target, {bool keepSource = false}) {
  using((arena) {
    if (Platform.isWindows) {
      final move = _kernel
          .lookupFunction<
            Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32),
            int Function(Pointer<Utf16>, Pointer<Utf16>, int)
          >('MoveFileExW');
      // Neither REPLACE_EXISTING nor COPY_ALLOWED.
      if (move(
            source.path.toNativeUtf16(allocator: arena),
            target.toNativeUtf16(allocator: arena),
            0,
          ) ==
          0) {
        throw FileSystemException(
          'Cannot install without replacement',
          source.path,
        );
      }
    } else {
      _linkVacant(source.path, target);
      if (!keepSource) source.deleteSync();
    }
  });
}

// link(2) fails on any existing destination, including a dangling link.
void _linkVacant(String source, String target) {
  final link = DynamicLibrary.process()
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Pointer<Utf8>),
        int Function(Pointer<Utf8>, Pointer<Utf8>)
      >('link');
  final result = using(
    (arena) => link(
      source.toNativeUtf8(allocator: arena),
      target.toNativeUtf8(allocator: arena),
    ),
  );
  if (result != 0) {
    throw FileSystemException('Cannot link without replacement', source);
  }
}

final _kernel = DynamicLibrary.open('kernel32.dll');
typedef _Handle = Pointer<Void>;
final _open = _kernel
    .lookupFunction<
      _Handle Function(
        Pointer<Utf16>,
        Uint32,
        Uint32,
        Pointer<Void>,
        Uint32,
        Uint32,
        _Handle,
      ),
      _Handle Function(
        Pointer<Utf16>,
        int,
        int,
        Pointer<Void>,
        int,
        int,
        _Handle,
      )
    >('CreateFileW');
final _close = _kernel
    .lookupFunction<Int32 Function(_Handle), int Function(_Handle)>(
      'CloseHandle',
    );
final _info = _kernel
    .lookupFunction<
      Int32 Function(_Handle, Int32, Pointer<Void>, Uint32),
      int Function(_Handle, int, Pointer<Void>, int)
    >('GetFileInformationByHandleEx');
final _set = _kernel
    .lookupFunction<
      Int32 Function(_Handle, Int32, Pointer<Void>, Uint32),
      int Function(_Handle, int, Pointer<Void>, int)
    >('SetFileInformationByHandle');
final _read = _kernel
    .lookupFunction<
      Int32 Function(
        _Handle,
        Pointer<Uint8>,
        Uint32,
        Pointer<Uint32>,
        Pointer<Void>,
      ),
      int Function(_Handle, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)
    >('ReadFile');

_Handle _acquire(String path, {required bool exclusive}) {
  final handle = using(
    (arena) => _open(
      path.toNativeUtf16(allocator: arena),
      exclusive ? 0x80010000 : 0, // GENERIC_READ | DELETE, or metadata only
      exclusive ? 0 : 7,
      nullptr,
      3,
      0x00200000,
      nullptr,
    ),
  ); // OPEN_EXISTING, OPEN_REPARSE_POINT
  if (handle.address == Pointer<Void>.fromAddress(-1).address) {
    throw FileSystemException('Unable to secure file', path);
  }
  return handle;
}

typedef _Stamp = (int, int, int, int);
_Stamp _stamp(_Handle h, String path) => using((arena) {
  // FILE_BASIC_INFO. Refuse reparse points, even when the referent matches.
  final basic = arena<Uint64>(5);
  final id = arena<Uint64>(3);
  if (_info(h, 0, basic.cast(), 40) == 0 ||
      (basic[4] & 0x400) != 0 ||
      _info(h, 18, id.cast(), 24) == 0 ||
      (id[1] == 0 && id[2] == 0)) {
    throw FileSystemException('Cannot establish file identity', path);
  }
  // FILE_ID_INFO: volume serial + 128-bit file id. Ignore rename time.
  return (id[0], id[1], id[2], basic[2]);
});

Stream<List<int>> _contents(_Handle h, String path) async* {
  const size = 128 * 1024;
  final buffer = malloc<Uint8>(size);
  final count = calloc<Uint32>();
  try {
    var chunks = 0;
    while (true) {
      if (_read(h, buffer, size, count, nullptr) == 0) {
        throw FileSystemException('Cannot verify file contents', path);
      }
      if (count.value == 0) return;
      yield buffer.asTypedList(count.value);
      if (++chunks % 16 == 0) await Future<void>.delayed(Duration.zero);
    }
  } finally {
    calloc.free(count);
    malloc.free(buffer);
  }
}

// Keep a metadata handle open to prevent file id reuse. The handle does not
// prevent another writer from moving, replacing or editing the publication.
final class FileWitness {
  FileWitness._(this._pin, this._identity, this._digest, [this._link]);
  _Handle? _pin;
  final File? _link;
  final _Stamp? _identity;
  final Digest? _digest;

  static Future<FileWitness> capture(
    File file, {
    Directory? originalDirectory,
  }) async {
    final path = file.path;
    final pin = Platform.isWindows ? _acquire(path, exclusive: false) : null;
    try {
      final identity = pin == null ? null : _stamp(pin, path);
      if (pin != null) {
        final reader = _acquire(path, exclusive: true);
        try {
          if (identity != _stamp(reader, path)) {
            throw FileSystemException('File changed before capture', path);
          }
          return FileWitness._(
            pin,
            identity,
            await sha256.bind(_contents(reader, path)).single,
          );
        } finally {
          _close(reader);
        }
      }
      // Pin the original inode across the move to private storage. A hard
      // link can prove identity, but cannot authorize a shared-path unlink.
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.file) {
        throw FileSystemException('Expected a regular file', path);
      }
      if (originalDirectory == null) {
        // The private staging name remains linked until the commit decision.
        return FileWitness._(
          null,
          null,
          await sha256.bind(file.openRead()).single,
          file,
        );
      }
      final link = File('${originalDirectory.path}/original');
      _linkVacant(path, link.path);
      final digest = await sha256.bind(link.openRead()).single;
      return FileWitness._(null, null, digest, link);
    } catch (_) {
      if (pin != null) _close(pin);
      rethrow;
    }
  }

  Future<void> unlinkOriginal() async {
    await _link?.delete();
  }

  // Both ordinary aliases may be removed while a writer still holds an
  // open descriptor. Keep a last private name until the kernel excludes
  // writers AND the bytes still match the admission snapshot.
  Future<bool> retireBackup(File backup) async {
    await verify(backup);
    final retained = File('${File(backup.path).parent.path}/retained');
    _linkVacant(backup.path, retained.path);
    await unlinkOriginal();
    await backup.delete();
    return _retirePrivate(retained);
  }

  Future<bool> _retirePrivate(File file) async {
    final lease = PrivateReadLease.acquire(file.path);
    if (lease == null) return false;
    try {
      if (await sha256.bind(file.openRead()).single != _digest ||
          !lease.intact) {
        return false;
      }
      file.deleteSync();
      return true;
    } finally {
      lease.close();
    }
  }

  // A pre-check alone cannot authorize an unlink of a public POSIX path.
  // Move the candidate to a private name, then recheck its inode and bytes.
  // If a writer won the rename race, put its file back without replacement.
  Future<void> withdraw(File target) async {
    if (Platform.isWindows) {
      await verify(target, remove: true);
      return;
    }
    await verify(target);
    final candidate = await target.rename('${_link!.parent.path}/withdrawn');
    try {
      if (!await FileSystemEntity.identical(candidate.path, _link.path) ||
          !await _retirePrivate(candidate)) {
        throw FileSystemException(
          'Publication changed or still in use',
          target.path,
        );
      }
    } catch (_) {
      installVacant(candidate, target.path);
      rethrow;
    }
  }

  void release() {
    final pin = _pin;
    _pin = null;
    if (pin != null) _close(pin);
  }

  Future<void> verify(File file, {bool remove = false}) async {
    final path = file.path;
    if (!Platform.isWindows) {
      if (remove ||
          _link == null ||
          !await FileSystemEntity.identical(path, _link.path) ||
          await sha256.bind(File(path).openRead()).single != _digest) {
        throw FileSystemException('Cannot prove exclusive ownership', path);
      }
      return;
    }
    final h = _acquire(path, exclusive: true);
    try {
      if (_pin == null ||
          _identity != _stamp(h, path) ||
          await sha256.bind(_contents(h, path)).single != _digest) {
        throw FileSystemException('File changed during transfer', path);
      }
      if (remove) {
        // FileDispositionInfo acts on the exact locked file we just verified.
        final ok = using((arena) {
          final disposition = arena<Uint32>()..value = 1;
          return _set(h, 4, disposition.cast(), 4);
        });
        if (ok == 0) {
          throw FileSystemException('Cannot retire verified file', path);
        }
      }
    } finally {
      _close(h);
    }
  }
}
