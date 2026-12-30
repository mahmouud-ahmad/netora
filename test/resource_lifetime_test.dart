import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:netora/netora.dart';
import 'package:netora/src/transfer/execution.dart';
import 'package:test/test.dart';

final class _Token extends CancelToken {
  int subscriptions = 0;
  @override
  Future<DioException> get whenCancel {
    subscriptions++;
    return super.whenCancel;
  }
}

final class _Clock implements MonotonicClock {
  bool broken = false;
  @override
  Duration get elapsed {
    if (broken) throw StateError('clock failed');
    return const Duration(seconds: 1);
  }
}

final class _Adapter implements HttpClientAdapter {
  int calls = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    return ResponseBody.fromBytes(
      [1, 2],
      200,
      headers: {
        'content-length': ['2'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'one subscription cancels all active waits and absorbs late errors',
    () async {
      final token = _Token();
      final control = TransferControl(token, () {});
      for (var i = 0; i < 1000; i++) {
        expect(await control.wait(Future.value(i)), i);
      }
      final first = Completer<int>();
      final second = Completer<void>();
      final cancelled = throwsA(isA<RequestCancelledException>());
      final checks = [
        expectLater(control.wait(first.future), cancelled),
        expectLater(control.wait(second.future), cancelled),
      ];
      token.cancel();
      await Future.wait(checks).timeout(const Duration(seconds: 3));
      first.completeError(StateError('late failure'));
      second.complete();
      await expectLater(control.wait(Future.value(1)), cancelled);
      expect(token.subscriptions, 1);
    },
  );

  test('work errors propagate without cancelling the next wait', () async {
    final control = TransferControl(CancelToken(), () {});
    final error = StateError('source failed');
    await expectLater(
      control.wait(Future<int>.error(error)),
      throwsA(same(error)),
    );
    expect(await control.wait(Future.value(2)), 2);
  });

  test(
    'clock failure before dispatch releases the borrowed interceptor',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://fixture.invalid'));
      addTearDown(() => dio.close(force: true));
      final adapter = _Adapter();
      dio.httpClientAdapter = adapter;
      final original = dio.interceptors.toList();
      final client = DioApiClient(
        dio: dio,
        clock: _Clock()..broken = true,
        observability: const ObservabilityConfig(enableMetrics: true),
      );
      expect(dio.interceptors.length, original.length + 1);
      await expectLater(client.get<Object?>('/item'), throwsStateError);
      client.close();
      expect(adapter.calls, 0);
      expect(dio.interceptors.toList(), original);
    },
  );

  test('a reporting clock failure cannot undo a successful download', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://fixture.invalid'))
      ..httpClientAdapter = _Adapter();
    final clock = _Clock();
    final transfers = <TransferEvent>[];
    final requests = <NetworkMetrics>[];
    final client = DioFileTransferClient(
      dio: dio,
      clock: clock,
      observability: ObservabilityConfig(
        enableMetrics: true,
        metricsObserver: requests.add,
      ),
      transferObservability: TransferObservabilityConfig(
        enableMetrics: true,
        metricsObserver: transfers.add,
      ),
    );
    addTearDown(() {
      client.close();
      dio.close(force: true);
    });
    final destination = MemoryTransferDestination();
    final result = await client.download(
      DownloadRequest(
        path: '/file',
        destination: destination,
        validateIntegrity: (_) {
          clock.broken = true;
          return true;
        },
      ),
    );
    expect(result.totalSize, 2);
    expect(destination.bytes, [1, 2]);
    expect(transfers.single.status, TransferStatus.completed);
    expect(transfers.single.duration, Duration.zero);
    expect(
      requests.where((e) => e.logicalRequestCount == 1).single.outcome,
      NetworkOutcome.success,
    );
  });
}
