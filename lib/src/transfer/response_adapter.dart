import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'execution.dart';
import 'response_gate.dart';

// A scoped, configuration-free adapter wrapper. Non-transfer calls pass through.
void Function() retainResponseAdapter(Dio dio) {
  final existing = dio.httpClientAdapter;
  final adapter = existing is TransferResponseAdapter
      ? existing
      : TransferResponseAdapter(existing);
  if (!identical(existing, adapter)) dio.httpClientAdapter = adapter;
  adapter.leases++;
  var released = false;
  return () {
    if (released) return;
    released = true;
    adapter.leases--;
    if (adapter.leases == 0 && identical(dio.httpClientAdapter, adapter)) {
      dio.httpClientAdapter = adapter.delegate;
    }
  };
}

final class TransferResponseAdapter implements HttpClientAdapter {
  TransferResponseAdapter(this.delegate);
  final HttpClientAdapter delegate;
  int leases = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = await delegate.fetch(options, requestStream, cancelFuture);
    final transfer = options.extra[transferExecutionKey];
    if (transfer is TransferExecution && transfer.streamResponse) {
      if (transfer.responsesReleased ||
          (options.cancelToken?.isCancelled ?? false)) {
        await body.stream
            .listen(null, onError: (Object _, StackTrace _) {})
            .cancel();
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.cancel,
        );
      }
      final gate = ResponseGate(body.stream);
      transfer.responseGates.add(gate);
      body.stream = gate.stream();
    }
    return body;
  }

  @override
  void close({bool force = false}) => delegate.close(force: force);
}
