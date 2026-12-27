// Monotonic elapsed time, injectable for deterministic scheduling and metrics.
abstract interface class MonotonicClock {
  Duration get elapsed;
}

// Passive stopwatch clock; does not allocate timers or require disposal.
final class StopwatchClock implements MonotonicClock {
  StopwatchClock() : _watch = Stopwatch()..start();
  final Stopwatch _watch;
  @override
  Duration get elapsed => _watch.elapsed;
}

Duration elapsedSince(MonotonicClock clock, Duration start) {
  final elapsed = clock.elapsed - start;
  return elapsed.isNegative ? Duration.zero : elapsed;
}
