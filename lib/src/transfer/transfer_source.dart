import 'platform_stub.dart' if (dart.library.io) 'platform_io.dart' as platform;

// Reader factories must return fresh, identical content when replayable is true.
abstract class TransferSource {
  const TransferSource();
  factory TransferSource.fromBytes(
    List<int> bytes, {
    String? filename,
    String? contentType,
  }) = BytesTransferSource;
  factory TransferSource.fromPath(
    String path, {
    String? filename,
    String? contentType,
    bool replayable,
  }) = PathTransferSource;
  factory TransferSource.fromReader(
    Stream<List<int>> Function() reader, {
    int? length,
    bool replayable,
    String? filename,
    String? contentType,
  }) = ReaderTransferSource;
  factory TransferSource.fromStream(
    Stream<List<int>> stream, {
    int? length,
    String? filename,
    String? contentType,
  }) => ReaderTransferSource(
    () => stream,
    length: length,
    filename: filename,
    contentType: contentType,
  );
  bool get replayable;
  String? get filename;
  String? get contentType;
  Future<int?> contentLength();
  Stream<List<int>> openRead();
  @override
  String toString() => 'TransferSource(redacted)';
}

final class BytesTransferSource extends TransferSource {
  BytesTransferSource(List<int> bytes, {this.filename, this.contentType})
    : _bytes = List<int>.unmodifiable(bytes) {
    if (_bytes.any((b) => b < 0 || b > 255)) {
      throw ArgumentError('Invalid byte');
    }
  }
  final List<int> _bytes;
  @override
  final String? filename;
  @override
  final String? contentType;
  @override
  bool get replayable => true;
  @override
  Future<int?> contentLength() async => _bytes.length;
  @override
  Stream<List<int>> openRead() => Stream.value(_bytes);
}

final class ReaderTransferSource extends TransferSource {
  ReaderTransferSource(
    this.reader, {
    this.length,
    this.replayable = false,
    this.filename,
    this.contentType,
  }) {
    if (length != null && length! < 0) {
      throw ArgumentError('Length must be nonnegative');
    }
  }
  final Stream<List<int>> Function() reader;
  final int? length;
  bool _opened = false;
  @override
  final bool replayable;
  @override
  final String? filename;
  @override
  final String? contentType;
  @override
  Future<int?> contentLength() async => length;
  @override
  Stream<List<int>> openRead() {
    if (_opened && !replayable) {
      throw StateError('One-shot source has already been opened');
    }
    _opened = true;
    return reader();
  }
}

final class PathTransferSource extends TransferSource {
  PathTransferSource(
    this.path, {
    String? filename,
    this.contentType,
    this.replayable = false,
  }) : filename = filename ?? path.replaceAll('\\', '/').split('/').last {
    if (path.isEmpty || path.contains('\u0000')) {
      throw ArgumentError('Invalid source path');
    }
  }
  final String path;
  @override
  final String? filename;
  @override
  final String? contentType;
  @override
  final bool replayable;
  @override
  Future<int?> contentLength() => platform.sourceLength(path);
  @override
  Stream<List<int>> openRead() => platform.sourceRead(path);
}
