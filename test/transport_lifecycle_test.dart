import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:test/test.dart';
import 'package:reusable_network/reusable_network.dart';
import 'package:reusable_network/src/observability/correlation_guard.dart';
import 'package:reusable_network/src/observability/tracker.dart';
import 'package:reusable_network/src/transfer/response_gate.dart';

void main() {
  test('shared interceptors survive duplicate disposal of one client', () {
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    final guard = CorrelationGuardInterceptor();
    final observer = AttemptObserverInterceptor();
    dio.interceptors.addAll([guard, observer]);
    final releaseGuard = guard.retain(dio);
    final releaseObserver = observer.retain(dio);
    final lastGuard = guard.retain(dio);
    final lastObserver = observer.retain(dio);
    releaseGuard();
    releaseGuard();
    releaseObserver();
    releaseObserver();
    expect(dio.interceptors, containsAll([guard, observer]));
    lastObserver();
    expect(dio.interceptors, contains(guard));
    expect(dio.interceptors, isNot(contains(observer)));
    lastGuard();
    expect(dio.interceptors, isNot(contains(guard)));
  });

  test(
    'unopened response cancellation releases its stream exactly once',
    () async {
      var cancelled = 0;
      final body = StreamController<Uint8List>(
        onCancel: () {
          cancelled++;
        },
      );
      final gate = ResponseGate(body.stream);
      final drain = gate.stream().drain<void>();
      await gate.dispose();
      await drain;
      await body.close();
      expect(cancelled, 1);
    },
  );

  test('a response is delivered only after its gate is opened', () async {
    final bytes = Uint8List.fromList([1, 2]);
    final gate = ResponseGate(Stream.value(bytes));
    final seen = <Uint8List>[];
    final done = gate.stream().forEach(seen.add);
    await Future<void>.delayed(Duration.zero);
    expect(seen, isEmpty);
    gate.open();
    await done;
    await gate.dispose();
    expect(seen.single, bytes);
  });

  test(
    'file destinations lock paths, resume partial data and publish atomically',
    () async {
      final dir = await Directory.systemTemp.createTemp('give-transfer-');
      addTearDown(() => dir.delete(recursive: true));
      final target = File('${dir.path}/target');
      final destination = TransferDestination.fromPath(target.path);
      Future<TransferWriteSession> begin(int offset) => destination.begin(
        offset: offset,
        overwrite: false,
        partialPolicy: PartialDownloadPolicy.preserve,
      );
      final first = await begin(0);
      await first.write([1, 2]);
      await expectLater(begin(0), throwsA(isA<TransferException>()));
      await first.abort();
      expect(await target.exists(), isFalse);
      final resumed = await begin(2);
      await resumed.write([3]);
      await resumed.commit(() {});
      expect(await target.readAsBytes(), [1, 2, 3]);
      expect(await File('${target.path}.part').exists(), isFalse);
      expect(destination.toString(), 'TransferDestination(redacted)');
      expect(
        () =>
            TransferDestination.fromPath(target.path, partialPath: target.path),
        throwsArgumentError,
      );
    },
  );
}
