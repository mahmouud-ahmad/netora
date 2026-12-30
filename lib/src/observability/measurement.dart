import '../timing.dart';

// Observers must not change a request result or strand a Dio handler.
// Admission and retry budgets still read their clock directly.
Duration? sampleTime(MonotonicClock clock) {
  try {
    return clock.elapsed;
  } catch (_) {
    return null;
  }
}

Duration observedDuration(MonotonicClock clock, Duration? start) {
  if (start == null) return Duration.zero;
  final end = sampleTime(clock);
  return end == null || end < start ? Duration.zero : end - start;
}
