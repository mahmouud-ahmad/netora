import 'dart:async';
import 'dart:math' as math;

import '../cancellation.dart';
import '../errors.dart';

enum RetryFailureKind {
  http,
  connection,
  connectionTimeout,
  sendTimeout,
  receiveTimeout,
  transformTimeout,
}

enum RetryJitter { none, full }

const retryRequestSettingsKey = 'reusable_network.retry.settings';
const maxSafeDelayMicroseconds = 9007199254740991;

// Metadata overrides. False replay permission is mandatory even for custom policy.
final class RetryRequestSettings {
  const RetryRequestSettings({this.config, this.allowReplay});
  final RetryConfig? config;
  final bool? allowReplay;
}

// Safe policy input; no transport, credentials, bodies or URLs.
final class RetryContext {
  const RetryContext({
    required this.method,
    required this.failure,
    required this.retries,
    this.statusCode,
    this.allowReplay,
  });
  final String method;
  final RetryFailureKind failure;
  final int retries;
  final int? statusCode;
  final bool? allowReplay;
}

abstract interface class RetryPolicy {
  bool shouldRetry(RetryContext context);
}

// GET/HEAD only unless a request explicitly opts into backend-safe replay.
final class DefaultRetryPolicy implements RetryPolicy {
  const DefaultRetryPolicy();
  @override
  bool shouldRetry(RetryContext context) =>
      context.allowReplay ?? ['GET', 'HEAD'].contains(context.method);
}

// Immutable retry settings. maxRetries counts additional general attempts.
// Status 500 is excluded by default; enabling it is an application decision.
final class RetryConfig {
  RetryConfig({
    this.enabled = false,
    this.maxRetries = 2,
    this.initialDelay = const Duration(milliseconds: 200),
    this.maxDelay = const Duration(seconds: 30),
    this.multiplier = 2,
    this.jitter = RetryJitter.full,
    Set<int> retryableStatuses = const {408, 429, 502, 503, 504},
    Set<RetryFailureKind> retryableFailures = const {
      RetryFailureKind.connection,
      RetryFailureKind.connectionTimeout,
      RetryFailureKind.sendTimeout,
      RetryFailureKind.receiveTimeout,
    },
    this.respectRetryAfter = true,
    this.maxTotalRetryDuration,
    this.policy = const DefaultRetryPolicy(),
    this.scheduler = const TimerRetryScheduler(),
    double Function()? random,
    DateTime Function()? utcNow,
  }) : retryableStatuses = Set.unmodifiable(retryableStatuses),
       retryableFailures = Set.unmodifiable(retryableFailures),
       random = random ?? math.Random().nextDouble,
       utcNow = utcNow ?? DateTime.now {
    if (maxRetries < 0 ||
        initialDelay.isNegative ||
        maxDelay.isNegative ||
        initialDelay > maxDelay ||
        maxDelay.inMicroseconds > maxSafeDelayMicroseconds ||
        !multiplier.isFinite ||
        multiplier < 1 ||
        (maxTotalRetryDuration?.isNegative ?? false) ||
        (maxTotalRetryDuration?.inMicroseconds ?? 0) >
            maxSafeDelayMicroseconds ||
        this.retryableStatuses.any((code) => code < 100 || code > 599)) {
      throw ArgumentError('Invalid retry configuration');
    }
  }
  final bool enabled;
  final int maxRetries;
  final Duration initialDelay;
  final Duration maxDelay;
  final double multiplier;
  final RetryJitter jitter;
  final Set<int> retryableStatuses;

  // Transport kinds; HTTP eligibility is controlled by retryableStatuses.
  final Set<RetryFailureKind> retryableFailures;
  final bool respectRetryAfter;

  // Bounds elapsed time before retry dispatch, including original attempt time.
  // It does not abort an already running attempt; transport timeouts still apply.
  final Duration? maxTotalRetryDuration;
  final RetryPolicy policy;
  final RetryScheduler scheduler;
  final double Function() random;
  final DateTime Function() utcNow;
}

// Exponential backoff with full uniform jitter [0, capped exponential delay].
final class ExponentialBackoff {
  const ExponentialBackoff();
  Duration delay(RetryConfig config, int retryIndex) {
    if (retryIndex < 0) throw ArgumentError('retryIndex must be nonnegative');
    final initial = config.initialDelay.inMicroseconds;
    final maximum = config.maxDelay.inMicroseconds;
    if (initial == 0 || maximum == 0) return Duration.zero;
    final capIndex = config.multiplier == 1
        ? double.infinity
        : math.log(maximum / initial) / math.log(config.multiplier);
    final exponential = retryIndex >= capIndex
        ? maximum
        : math.min(
            maximum,
            (initial * math.pow(config.multiplier, retryIndex)).floor(),
          );
    if (config.jitter == RetryJitter.none) {
      return Duration(microseconds: exponential);
    }
    final sample = config.random();
    if (!sample.isFinite || sample < 0 || sample > 1) {
      throw ArgumentError('Random sample must be in [0, 1]');
    }
    return Duration(microseconds: (sample * exponential).floor());
  }
}

// Injectable asynchronous scheduling. Implementations must observe cancellation
// and release their timer/subscription before completing.
abstract interface class RetryScheduler {
  Future<void> wait(Duration delay, RequestCancellation cancellation);
}

final class TimerRetryScheduler implements RetryScheduler {
  const TimerRetryScheduler();
  @override
  Future<void> wait(Duration delay, RequestCancellation cancellation) {
    if (delay.isNegative) throw ArgumentError('Delay must be nonnegative');
    if (delay.inMicroseconds > maxSafeDelayMicroseconds) {
      throw ArgumentError('Delay exceeds portable duration range');
    }
    final done = Completer<void>();
    if (cancellation.isCancelled) {
      done.completeError(
        RequestCancelledException(
          'Request cancelled',
          const ExceptionContext(),
        ),
      );
      return done.future;
    }
    Timer? timer;
    void Function()? detach;
    detach = cancellation.subscribe(() {
      timer?.cancel();
      detach?.call();
      if (!done.isCompleted) {
        done.completeError(
          RequestCancelledException(
            'Request cancelled',
            const ExceptionContext(),
          ),
        );
      }
    });
    var remaining = delay.inMicroseconds;
    void scheduleChunk() {
      // JavaScript timers have a signed 32-bit millisecond limit. One-day
      // chunks stay portable, and rounding up never shortens a server minimum.
      final chunk = math.min(remaining, const Duration(days: 1).inMicroseconds);
      final milliseconds = (chunk + 999) ~/ 1000;
      timer = Timer(Duration(milliseconds: milliseconds), () {
        remaining -= chunk;
        if (done.isCompleted) return;
        if (remaining > 0) {
          scheduleChunk();
        } else {
          detach?.call();
          done.complete();
        }
      });
    }

    scheduleChunk();
    return done.future;
  }
}
