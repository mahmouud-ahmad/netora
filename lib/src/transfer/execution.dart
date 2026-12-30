import 'dart:async';

import 'package:dio/dio.dart';

import '../errors.dart';
import 'response_gate.dart';
import 'transfer_errors.dart';

const transferExecutionKey = 'netora.transfer.execution';

// Private capability created only by the transfer implementation.
final class TransferExecution {
  TransferExecution({
    this.buildBody,
    this.replayable = false,
    this.streamResponse = false,
    this.prepare,
    this.consume,
  });
  final Future<Object?> Function(TransferControl)? buildBody;
  final bool replayable;
  final bool streamResponse;
  final Future<void> Function(RequestOptions, TransferControl)? prepare;
  final Future<Object?> Function(Response<Object?>, TransferControl)? consume;
  late TransferControl control;
  bool consuming = false;
  final Set<CancelToken> _responseTokens = {};
  final Set<ResponseGate> responseGates = {};
  bool responsesReleased = false;
  void openResponses() {
    for (final gate in responseGates) {
      gate.open();
    }
  }

  CancelToken responseToken(CancelToken logical) {
    final token = CancelToken();
    _responseTokens.add(token);
    final weak = WeakReference(token);
    logical.whenCancel.then<void>((error) => weak.target?.cancel(error.error));
    if (logical.isCancelled) token.cancel(logical.cancelError!.error);
    return token;
  }

  Future<void> releaseResponses() async {
    responsesReleased = true;
    for (final token in _responseTokens) {
      token.cancel();
    }
    _responseTokens.clear();
    // Allow Dio's response cancellation callbacks to stop subscriptions/timers.
    await Future<void>.value();
    final failures = <Object>[];
    for (final gate in responseGates) {
      try {
        await gate.dispose();
      } catch (error) {
        failures.add(error);
      }
    }
    responseGates.clear();
    if (failures.isNotEmpty) {
      throw TransferCleanupException(
        primaryFailure: null,
        cleanupFailures: failures,
      );
    }
  }

  @override
  String toString() => 'TransferExecution(redacted)';
}

final class TransferControl {
  TransferControl(this.token, this.check) {
    // One subscription for the transfer, independent of the number of chunks.
    token.whenCancel.then<void>(_cancel);
  }
  final CancelToken token;
  final void Function() check;
  final _pending = <Completer<Object?>>{};

  void _cancel(DioException error) {
    if (_pending.isEmpty) return;
    final failure = const DioErrorMapper().map(error, error.stackTrace);
    for (final waiter in _pending) {
      if (!waiter.isCompleted) waiter.completeError(failure, error.stackTrace);
    }
    _pending.clear();
  }

  Future<T> wait<T>(Future<T> work) async {
    final waiter = Completer<T>();
    _pending.add(waiter);
    // Always observe work, including errors arriving after cancellation.
    work.then<void>(
      (value) {
        if (!waiter.isCompleted) waiter.complete(value);
      },
      onError: (Object error, StackTrace trace) {
        if (!waiter.isCompleted) waiter.completeError(error, trace);
      },
    );
    try {
      if (token.cancelError case final error?) _cancel(error);
      final value = await waiter.future;
      check();
      return value;
    } finally {
      _pending.remove(waiter);
    }
  }
}
