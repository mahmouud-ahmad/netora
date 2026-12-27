// One-shot cancellation signal. Share a signal to cancel a group of requests.
// Cancellation after completion has no effect on completed responses.
final class RequestCancellation {
  bool _cancelled = false;
  final Set<void Function()> _listeners = {};

  // Whether cancellation has been requested.
  bool get isCancelled => _cancelled;

  // Idempotently cancel all subscribed requests.
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final listeners = List<void Function()>.of(_listeners);
    _listeners.clear();
    Object? firstError;
    StackTrace? firstTrace;
    for (final listener in listeners) {
      try {
        listener();
      } catch (error, trace) {
        firstError ??= error;
        firstTrace ??= trace;
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstTrace!);
    }
  }

  // Subscribe to cancellation; the returned function removes the subscription.
  // Already cancelled signals invoke the listener immediately.
  void Function() subscribe(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
    return () => _listeners.remove(listener);
  }
}
