import 'dart:io';

import 'package:netora/netora.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late File target;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('netora-retire-');
    addTearDown(() => root.delete(recursive: true));
    target = File('${root.path}/target');
  });

  Future<TransferWriteSession> open() =>
      TransferDestination.fromPath(target.path).begin(
        offset: 0,
        overwrite: true,
        partialPolicy: PartialDownloadPolicy.delete,
      );

  test(
    'conflicts without an original leave no empty staging directory',
    () async {
      for (var i = 0; i < 16; i++) {
        final s = await open();
        await s.write([i]);
        var step = 0;
        await expectLater(
          s.commit(() {
            if (++step == 3) {
              target.renameSync('${root.path}/moved-$i');
              target.writeAsStringSync('writer-$i');
              throw StateError('cancel');
            }
          }),
          throwsA(isA<TransferException>()),
        );
        await s.abort();
        await s.abort();
        expect(await target.readAsString(), 'writer-$i');
        await target.rename('${root.path}/writer-$i');
        expect(root.listSync().whereType<Directory>(), isEmpty);
      }
    },
  );

  test('conflict cleanup never removes unexpected files', () async {
    final s = await open();
    await s.write([1]);
    final dir = root.listSync().whereType<Directory>().single;
    final extra = File('${dir.path}/unexpected');
    var step = 0;
    final stop = StateError('cancel');
    try {
      await s.commit(() {
        if (++step == 3) {
          extra.writeAsStringSync('keep');
          target.writeAsStringSync('writer');
          throw stop;
        }
      });
      fail('Expected a conflict');
    } on TransferException catch (error) {
      final details = error.cause as TransferCleanupException;
      expect(details.primaryFailure, same(stop));
      expect(details.cleanupFailures, hasLength(2));
    } finally {
      await s.abort();
    }
    expect(await extra.readAsString(), 'keep');
    expect(await target.readAsString(), 'writer');
    await (await open()).abort();
  });

  if (Platform.isLinux) {
    test(
      'an original still open for writing stays named after commit',
      () async {
        await target.writeAsString('original');
        final writer = await target.open(mode: FileMode.append);
        try {
          final s = await open();
          await s.write('staged'.codeUnits);
          await s.commit(() {});
          await s.abort();
          await writer.writeString('-late');
          await writer.flush();
        } finally {
          await writer.close();
        }
        final retained = root
            .listSync(recursive: true)
            .whereType<File>()
            .singleWhere((f) => f.path.endsWith('/retained'));
        expect(await retained.readAsString(), 'original-late');
        expect(await target.readAsString(), 'staged');
        await (await open()).abort();
      },
    );

    test(
      'a writer holding the publication prevents destructive rollback',
      () async {
        await target.writeAsString('original');
        final s = await open();
        await s.write('published'.codeUnits);
        RandomAccessFile? writer;
        var step = 0;
        final stop = StateError('cancel');
        try {
          await s.commit(() {
            if (++step == 3) {
              writer = target.openSync(mode: FileMode.append);
              throw stop;
            }
          });
          fail('Expected a conflict');
        } on TransferException catch (error) {
          final details = error.cause as TransferCleanupException;
          expect(details.primaryFailure, same(stop));
          final backup = File(
            (details.cleanupFailures.first as FileSystemException).path!,
          );
          expect(await backup.readAsString(), 'original');
          writer!.writeStringSync('-late');
        } finally {
          writer?.closeSync();
          await s.abort();
        }
        expect(await target.readAsString(), 'published-late');
      },
    );
  }
}
