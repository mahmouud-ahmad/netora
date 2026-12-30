import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

// Only lease private, regular files. Unlike advisory locks, a Linux read
// lease cannot be granted while a writer holds the inode open for writing.
// Unknown ABIs or unsupported filesystems must preserve the recovery name.
final class PrivateReadLease {
  PrivateReadLease._(this._fd);
  final int _fd;

  static const _setSignal = 10, _setLease = 1024, _getLease = 1025;
  static const _readLock = 0, _urgent = 23;
  static final _lib = DynamicLibrary.process();
  static final _open = _lib
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Int32),
        int Function(Pointer<Utf8>, int)
      >('open');
  static final _close = _lib
      .lookupFunction<Int32 Function(Int32), int Function(int)>('close');
  static final _fcntl = _lib
      .lookupFunction<
        Int32 Function(Int32, Int32, VarArgs<(Int32,)>),
        int Function(int, int, int)
      >('fcntl');

  static PrivateReadLease? acquire(String path) {
    if (!Platform.isLinux ||
        !const {
          Abi.linuxX64,
          Abi.linuxArm64,
          Abi.linuxIA32,
          Abi.linuxRiscv64,
        }.contains(Abi.current())) {
      return null;
    }
    // O_RDONLY | O_CLOEXEC. No process-wide signal handler is installed.
    final fd = using(
      (arena) => _open(path.toNativeUtf8(allocator: arena), 0x80000),
    );
    if (fd < 0) return null;
    // Request SIGURG (ignored by default) instead of fatal SIGIO. A break
    // request invalidates F_GETLEASE even before the kernel timeout expires.
    if (_fcntl(fd, _setSignal, _urgent) != 0 ||
        _fcntl(fd, _setLease, _readLock) != 0) {
      _close(fd);
      return null;
    }
    return PrivateReadLease._(fd);
  }

  bool get intact => _fcntl(_fd, _getLease, 0) == _readLock;
  void close() => _close(_fd);
}
