import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:reusable_network/reusable_network.dart';

// Offline composition. The only Dio-specific code is the fake adapter.
Future<void> main() async {
  final adapter = OfflineTransferAdapter();
  final dio = createDio(NetworkConfig(baseUrl: 'https://example.test'));
  dio.httpClientAdapter = adapter;
  final client = DioFileTransferClient(dio: dio);
  void progress(TransferProgress value) {
    if (value.status == TransferStatus.completed) {
      print(
        '${value.direction.name}: ${value.transferredBytes} bytes completed',
      );
    }
  }

  try {
    final uploaded = await client.upload<int>(
      UploadRequest(
        path: '/upload',
        files: [
          UploadFile(
            fieldName: 'document',
            filename: 'example.txt',
            contentType: 'text/plain',
            source: TransferSource.fromBytes([65, 66, 67]),
          ),
        ],
        fields: {'category': 'example'},
        onProgress: progress,
        config: RequestConfig(
          decoder: (data) => (data as Map<String, Object?>)['id'] as int,
        ),
      ),
    );
    print('Typed upload result: ${uploaded.response.data}');
    final destination = MemoryTransferDestination();
    final downloaded = await client.download(
      DownloadRequest(
        path: '/download',
        destination: destination,
        expectedSize: 4,
        onProgress: progress,
      ),
    );
    print('Download size: ${downloaded.totalSize}');

    final resumed = MemoryTransferDestination(initialPartial: [1, 2]);
    await client.download(
      DownloadRequest(
        path: '/resume',
        destination: resumed,
        resume: DownloadResume(
          offset: 2,
          etag: '"offline-v1"',
          expectedTotal: 4,
        ),
        onProgress: progress,
      ),
    );
    print('Resumed content size: ${resumed.bytes!.length}');

    final cancellation = RequestCancellation();
    final cancelled = client.download(
      DownloadRequest(
        path: '/slow',
        destination: MemoryTransferDestination(),
        config: RequestConfig(cancellation: cancellation),
      ),
    );
    final handled = cancelled.then<void>(
      (_) => throw StateError('Expected cancellation'),
      onError: (Object error, StackTrace trace) {
        if (error is! RequestCancelledException) {
          Error.throwWithStackTrace(error, trace);
        }
        print('Slow download cancelled safely');
      },
    );
    await adapter.slowStarted.future;
    cancellation.cancel();
    await handled;
  } finally {
    if (!adapter.slowReply.isCompleted) {
      adapter.slowReply.complete(ResponseBody.fromBytes([], 200));
    }
    client.close();
    dio.close(force: true);
  }
}

class OfflineTransferAdapter implements HttpClientAdapter {
  final slowStarted = Completer<void>();
  final slowReply = Completer<ResponseBody>();
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/slow') {
      slowStarted.complete();
      return slowReply.future;
    }
    if (options.path == '/upload') {
      await requestStream!.drain<void>();
      return ResponseBody.fromString(
        '{"id":7}',
        201,
        headers: {
          'content-type': ['application/json'],
        },
      );
    }
    if (options.path == '/resume') {
      return ResponseBody.fromBytes(
        [3, 4],
        206,
        headers: {
          'content-range': ['bytes 2-3/4'],
          'etag': ['"offline-v1"'],
          'content-length': ['2'],
        },
      );
    }
    return ResponseBody.fromBytes(
      [1, 2, 3, 4],
      200,
      headers: {
        'content-length': ['4'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
