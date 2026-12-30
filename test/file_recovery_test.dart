import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:netora/netora.dart';
import 'package:test/test.dart';

Future<TransferWriteSession> _begin(TransferDestination destination) =>
    destination.begin(
      offset: 0,
      overwrite: true,
      partialPolicy: PartialDownloadPolicy.delete,
    );

void main() {
  group('Native file recovery', () {
    late Directory root;
    late File target;
    late TransferDestination destination;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('netora-recovery-');
      addTearDown(() => root.delete(recursive: true));
      target = File('${root.path}/target');
      await target.writeAsString('original');
      destination = TransferDestination.fromPath(target.path);
    });

    for (final step in [2, 3]) {
      test('rollback restores original at checkpoint $step', () async {
        final session = await _begin(destination);
        await session.write([1, 2]);
        var calls = 0;
        final stop = StateError('cancel');
        await expectLater(
          session.commit(() {
            if (++calls == step) throw stop;
          }),
          throwsA(same(stop)),
        );
        await session.abort();
        expect(await target.readAsString(), 'original');
        expect(await root.list().length, 1);
        await (await _begin(destination)).abort();
      });
    }

    test(
      'a competing file survives and the backup remains recoverable',
      () async {
        final session = await _begin(destination);
        await session.write([1, 2]);
        var calls = 0;
        late final TransferCleanupException failure;
        try {
          await session.commit(() {
            if (++calls == 2) target.writeAsStringSync('other');
          });
          fail('Expected a destination conflict');
        } on TransferException catch (error) {
          expect(error.failure, TransferFailure.destination);
          expect(error.toDiagnostics().toString(), isNot(contains(root.path)));
          failure = error.cause as TransferCleanupException;
        }
        expect(failure.primaryFailure, isA<FileSystemException>());
        final restore = failure.cleanupFailures.single as FileSystemException;
        await session.abort();
        expect(await target.readAsString(), 'other');
        final backup = File(restore.path!);
        expect(backup.parent.parent.absolute.uri, root.absolute.uri);
        expect(await backup.readAsString(), 'original');
        final next = await _begin(destination);
        await session.abort();
        await expectLater(
          _begin(destination),
          throwsA(isA<TransferException>()),
        );
        await next.abort();
        await target.rename('${root.path}/other');
        await backup.rename(target.path);
        expect(await target.readAsString(), 'original');
      },
    );

    test('directory cleanup failure cannot undo publication', () async {
      final session = await _begin(destination);
      await session.write([1, 2]);
      final staging = root.listSync().whereType<Directory>().single;
      final extra = File('${staging.path}/unexpected');
      var calls = 0;
      await expectLater(
        session.commit(() {
          if (++calls == 3) extra.writeAsStringSync('keep');
        }),
        throwsA(
          isA<TransferCleanupException>()
              .having((e) => e.primaryFailure, 'primary', isNull)
              .having(
                (e) => e.cleanupFailures.first,
                'cleanup',
                isA<FileSystemException>(),
              ),
        ),
      );
      await session.abort();
      expect(await target.readAsBytes(), [1, 2]);
      expect(await extra.readAsString(), 'keep');
      await (await _begin(destination)).abort();
    });
  });

  for (final memory in [false, true]) {
    test(
      'rejected resume preserves only trusted bytes (memory=$memory)',
      () async {
        final root = await Directory.systemTemp.createTemp('netora-integrity-');
        addTearDown(() => root.delete(recursive: true));
        final target = File('${root.path}/output');
        final part = File('${target.path}.part');
        if (!memory) await part.writeAsBytes([1, 2]);
        final destination = memory
            ? MemoryTransferDestination(initialPartial: [1, 2])
            : TransferDestination.fromPath(target.path);
        final dio = Dio(BaseOptions(baseUrl: 'https://fixture.invalid'))
          ..httpClientAdapter = _ResumeAdapter();
        final client = DioFileTransferClient(dio: dio);
        addTearDown(() {
          client.close();
          dio.close(force: true);
        });
        DownloadRequest request(
          int offset, {
          bool reject = false,
          bool throwing = false,
        }) => DownloadRequest(
          path: '/file',
          destination: destination,
          partialPolicy: PartialDownloadPolicy.preserve,
          resume: DownloadResume(offset: offset, etag: '"v"', expectedTotal: 4),
          validateIntegrity: throwing
              ? (_) => throw StateError('validator')
              : reject
              ? (_) => false
              : null,
        );
        await expectLater(
          client.download(request(2, reject: true)),
          throwsA(
            isA<TransferException>().having(
              (e) => e.failure,
              'kind',
              TransferFailure.integrity,
            ),
          ),
        );
        if (destination is MemoryTransferDestination) {
          expect(destination.partialBytes, [1, 2]);
        } else {
          expect(await part.readAsBytes(), [1, 2]);
        }
        await expectLater(
          client.download(request(2, throwing: true)),
          throwsStateError,
        );
        await expectLater(
          client.download(request(4)),
          throwsA(isA<TransferException>()),
        );
        if (destination is MemoryTransferDestination) {
          expect(destination.bytes, isNull);
        } else {
          expect(await target.exists(), isFalse);
        }
        await client.download(request(2));
        expect(
          destination is MemoryTransferDestination
              ? destination.bytes
              : await target.readAsBytes(),
          [1, 2, 3, 4],
        );
      },
    );
  }

  test('an aborted memory session cannot overwrite a later download', () async {
    final destination = MemoryTransferDestination();
    final stale = await _begin(destination);
    await stale.write([1]);
    await stale.abort();
    final active = await _begin(destination);
    await expectLater(stale.commit(() {}), throwsStateError);
    await expectLater(_begin(destination), throwsA(isA<TransferException>()));
    await active.write([2]);
    await active.commit(() {});
    expect(destination.bytes, [2]);
  });
}

final class _ResumeAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final complete = options.headers['Range'] == 'bytes=4-';
    return ResponseBody.fromBytes(
      complete ? [] : [3, 4],
      complete ? 416 : 206,
      headers: {
        'etag': ['"v"'],
        'content-range': [complete ? 'bytes */4' : 'bytes 2-3/4'],
        'content-length': [complete ? '0' : '2'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
