import 'dart:async';
import 'dart:io';

import 'package:netora/netora.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late File target;
  late TransferDestination destination;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('netora-publication-');
    addTearDown(() => root.delete(recursive: true));
    target = File('${root.path}/target');
    destination = TransferDestination.fromPath(target.path);
  });

  Future<TransferWriteSession> begin() => destination.begin(
    offset: 0,
    overwrite: true,
    partialPolicy: PartialDownloadPolicy.delete,
  );

  for (final change in ['created', 'replaced', 'edited']) {
    test('preserve a target $change during download', () async {
      if (change != 'created') await target.writeAsString('old');
      final session = await begin();
      await session.write([1, 2, 3]);
      if (change == 'replaced') await target.rename('${root.path}/old');
      final expected = change == 'replaced' ? 'old' : 'new';
      await target.writeAsString(expected);
      await expectLater(
        session.commit(() {}),
        throwsA(isA<TransferException>()),
      );
      await session.abort();
      expect(await target.readAsString(), expected);
      await (await begin()).abort();
    });
  }

  for (final mode in [
    'identical replacement',
    'edit',
    'no original',
    'publication gap',
    'restore gap',
  ]) {
    test('external writer survives $mode', () async {
      final prior = mode != 'no original';
      if (prior) await target.writeAsString('original');
      final s = await begin();
      const staged = 'published';
      final other = mode == 'identical replacement' ? staged : 'competitor';
      await s.write(staged.codeUnits);
      final parent = Zone.current;
      final stop = StateError('cancel');
      var step = 0, armed = false, injected = false;
      void put() {
        target.writeAsStringSync(other, flush: true);
        expect(target.readAsStringSync(), other);
        injected = true;
      }

      final operation = IOOverrides.runZoned(
        () => s.commit(() {
          step++;
          if (step == 2 && mode.endsWith('gap')) {
            armed = true;
            if (mode == 'restore gap') throw stop;
          }
          if (step == 3) {
            if (mode.endsWith('gap')) fail('published over competitor');
            if (mode != 'edit') target.renameSync('${root.path}/moved');
            put();
            throw stop;
          }
        }),
        fseGetType: (path, follow) async {
          final type = await parent.run(
            () => FileSystemEntity.type(path, followLinks: follow),
          );
          if (armed &&
              !injected &&
              type == FileSystemEntityType.notFound &&
              File(path).absolute.uri == target.absolute.uri) {
            put();
          }
          return type;
        },
      );
      late final TransferCleanupException details;
      try {
        await operation;
        fail('Expected conflict');
      } on TransferException catch (e) {
        expect(e.failure, TransferFailure.destination);
        details = e.cause as TransferCleanupException;
        expect(e.toDiagnostics().toString(), isNot(contains(root.path)));
      } finally {
        await s.abort();
        await s.abort();
      }
      expect(injected, isTrue);
      expect(await target.readAsString(), other);
      if (mode != 'publication gap') expect(details.primaryFailure, same(stop));
      if (prior) {
        final cause = details.cleanupFailures.first as FileSystemException;
        final backup = File(cause.path!);
        expect(backup.parent.parent.absolute.uri, root.absolute.uri);
        expect(await backup.readAsString(), 'original');
      }
      await (await begin()).abort();
    });
  }

  test('restore only into a vacant name after publication was moved', () async {
    await target.writeAsString('original');
    final s = await begin();
    await s.write([7, 8, 9]);
    final moved = File('${root.path}/moved');
    var step = 0;
    final stop = StateError('cancel');
    await expectLater(
      s.commit(() {
        if (++step == 3) {
          target.renameSync(moved.path);
          throw stop;
        }
      }),
      throwsA(same(stop)),
    );
    await s.abort();
    expect(await target.readAsString(), 'original');
    expect(await moved.readAsBytes(), [7, 8, 9]);
  });
}
