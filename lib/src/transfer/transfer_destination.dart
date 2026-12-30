import 'dart:async';

import 'platform_stub.dart' if (dart.library.io) 'platform_io.dart' as platform;
import 'transfer_errors.dart';
import 'write_session.dart';

export 'write_session.dart' show PartialDownloadPolicy, TransferWriteSession;

abstract class TransferDestination {
  const TransferDestination();
  factory TransferDestination.fromPath(String path, {String? partialPath}) =>
      _PathDestination(platform.fileDestination(path, partialPath));
  factory TransferDestination.fromWriter(
    Future<void> Function(List<int>) write, {
    Future<void> Function()? flush,
  }) => WriterTransferDestination(write, flush: flush);
  factory TransferDestination.fromSink(StreamSink<List<int>> sink) =>
      SinkTransferDestination(sink);
  Future<TransferWriteSession> begin({
    required int offset,
    required bool overwrite,
    required PartialDownloadPolicy partialPolicy,
  });
  @override
  String toString() => 'TransferDestination(redacted)';
}

/// Keep the public destination factory independent of dart:io.
final class _PathDestination extends TransferDestination {
  const _PathDestination(this._open);

  final OpenFileSession _open;

  @override
  Future<TransferWriteSession> begin({
    required int offset,
    required bool overwrite,
    required PartialDownloadPolicy partialPolicy,
  }) =>
      _open(offset: offset, overwrite: overwrite, partialPolicy: partialPolicy);
}

final class MemoryTransferDestination extends TransferDestination {
  MemoryTransferDestination({
    List<int> initialPartial = const [],
    this.maxBytes = 8 * 1024 * 1024,
  }) : _partial = List<int>.of(initialPartial) {
    if (maxBytes < 0 || initialPartial.length > maxBytes) {
      throw ArgumentError('Invalid memory destination limit');
    }
  }
  final int maxBytes;
  List<int>? _bytes;
  List<int> _partial;
  bool _busy = false;
  List<int>? get bytes => _bytes == null ? null : List.unmodifiable(_bytes!);
  List<int> get partialBytes => List.unmodifiable(_partial);
  @override
  Future<TransferWriteSession> begin({
    required int offset,
    required bool overwrite,
    required PartialDownloadPolicy partialPolicy,
  }) async {
    if (_busy ||
        (_bytes != null && !overwrite) ||
        (offset > 0 && _partial.length != offset)) {
      throw const TransferException(TransferFailure.destination);
    }
    _busy = true;
    return _MemorySession(
      this,
      offset > 0 ? List.of(_partial) : [],
      partialPolicy,
    );
  }
}

final class _MemorySession implements StagedWriteSession {
  _MemorySession(this.owner, this.data, this.policy);
  final MemoryTransferDestination owner;
  final List<int> data;
  final PartialDownloadPolicy policy;
  bool _finished = false;
  void _checkOpen() {
    if (_finished) throw StateError('Inactive memory session');
  }

  @override
  Future<void> write(List<int> bytes) async {
    _checkOpen();
    if (data.length + bytes.length > owner.maxBytes) {
      throw const TransferException(TransferFailure.destination);
    }
    data.addAll(bytes);
  }

  @override
  Stream<List<int>> openRead() {
    _checkOpen();
    return Stream.value(List.unmodifiable(data));
  }

  @override
  Future<void> commit(void Function() checkActive) async {
    _checkOpen();
    checkActive();
    // The callback may have ended this session and released its lease.
    _checkOpen();
    owner._bytes = List.of(data);
    owner._partial = [];
    owner._busy = false;
    _finished = true;
  }

  @override
  Future<void> abort({bool discard = false}) async {
    if (_finished) return;
    if (!discard && policy == PartialDownloadPolicy.preserve) {
      owner._partial = List.of(data);
    }
    owner._busy = false;
    _finished = true;
  }
}

class WriterTransferDestination extends TransferDestination {
  const WriterTransferDestination(this.write, {this.flush});
  final Future<void> Function(List<int>) write;
  final Future<void> Function()? flush;
  @override
  Future<TransferWriteSession> begin({
    required int offset,
    required bool overwrite,
    required PartialDownloadPolicy partialPolicy,
  }) async {
    if (offset != 0) throw const TransferException(TransferFailure.resume);
    return _WriterSession(write, flush);
  }
}

class _WriterSession implements TransferWriteSession {
  _WriterSession(this.writer, this.flush);
  final Future<void> Function(List<int>) writer;
  final Future<void> Function()? flush;
  @override
  Future<void> write(List<int> bytes) => writer(bytes);
  @override
  Stream<List<int>> openRead() =>
      throw UnsupportedError('Writer does not expose readable content');
  @override
  Future<void> commit(void Function() checkActive) async {
    checkActive();
    await flush?.call();
    checkActive();
  }

  @override
  Future<void> abort() async {}
}

final class SinkTransferDestination extends WriterTransferDestination {
  SinkTransferDestination(StreamSink<List<int>> sink)
    : super((bytes) async {
        sink.add(bytes);
      }) {
    // Do not close or await completion of a consumer-owned sink.
    sink.done.then<void>((_) {}, onError: (Object _, StackTrace _) {});
  }
}
