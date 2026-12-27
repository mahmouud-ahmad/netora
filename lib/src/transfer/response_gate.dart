import 'dart:async';
import 'dart:typed_data';

final class ResponseGate {
  ResponseGate(this.source);
  final Stream<Uint8List> source;
  final _ready = Completer<void>();
  final _done = Completer<void>();
  bool _started = false, _disposed = false;
  void open() {
    if (!_ready.isCompleted) _ready.complete();
  }

  Stream<Uint8List> stream() async* {
    try {
      await _ready.future;
      if (_disposed) return;
      _started = true;
      yield* source;
    } finally {
      if (!_done.isCompleted) _done.complete();
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    open();
    if (_started) {
      await _done.future;
    } else {
      // Discarded headers may never subscribe to the original body at all.
      await source.listen(null, onError: (Object _, StackTrace _) {}).cancel();
    }
  }
}
