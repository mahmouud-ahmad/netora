import 'retry.dart';

// Parses delta-seconds and all three HTTP-date forms. Values beyond the portable
// duration bound return a sentinel above every allowed maxDelay, never wrap.
final class RetryAfterParser {
  const RetryAfterParser();

  // Strict HTTP date parsing, shared with private HTTP caching.
  DateTime? parseDate(String? value, {required DateTime now}) {
    if (value == null || value.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      return null;
    }
    return _date(value.trim(), now.toUtc());
  }

  Duration? parse(String? value, {required DateTime now}) {
    if (value == null) return null;
    final text = value.trim();
    if (RegExp(r'^\d+$').hasMatch(text)) {
      if (text.length > 32) return _excessive;
      final seconds = BigInt.parse(text);
      if (seconds * BigInt.from(1000000) >
          BigInt.from(maxSafeDelayMicroseconds)) {
        return _excessive;
      }
      return Duration(seconds: seconds.toInt());
    }
    final date = _date(text, now.toUtc());
    if (date == null) return null;
    final difference = date.difference(now.toUtc());
    if (difference.isNegative) return Duration.zero;
    if (difference.inMicroseconds > maxSafeDelayMicroseconds) return _excessive;
    return difference;
  }

  static const _excessive = Duration(
    microseconds: maxSafeDelayMicroseconds + 1,
  );
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  DateTime? _date(String text, DateTime now) {
    var match = RegExp(
      r'^(Mon|Tue|Wed|Thu|Fri|Sat|Sun), (\d{2}) ([A-Z][a-z]{2}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$',
    ).firstMatch(text);
    String? weekday;
    int? day, month, year, hour, minute, second;
    if (match != null) {
      weekday = match[1];
      day = int.parse(match[2]!);
      month = _months.indexOf(match[3]!) + 1;
      year = int.parse(match[4]!);
      hour = int.parse(match[5]!);
      minute = int.parse(match[6]!);
      second = int.parse(match[7]!);
    } else {
      match = RegExp(
        r'^(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday), (\d{2})-([A-Z][a-z]{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2}) GMT$',
      ).firstMatch(text);
      if (match != null) {
        weekday = match[1]!.substring(0, 3);
        day = int.parse(match[2]!);
        month = _months.indexOf(match[3]!) + 1;
        year = (now.year ~/ 100) * 100 + int.parse(match[4]!);
        hour = int.parse(match[5]!);
        minute = int.parse(match[6]!);
        second = int.parse(match[7]!);
        final candidate = DateTime.utc(year, month, day, hour, minute, second);
        final boundary = DateTime.utc(
          now.year + 50,
          now.month,
          now.day,
          now.hour,
          now.minute,
          now.second,
          now.millisecond,
          now.microsecond,
        );
        if (candidate.isAfter(boundary)) year -= 100;
      } else {
        match = RegExp(
          r'^(Mon|Tue|Wed|Thu|Fri|Sat|Sun) ([A-Z][a-z]{2}) ([ \d]\d) (\d{2}):(\d{2}):(\d{2}) (\d{4})$',
        ).firstMatch(text);
        if (match == null) return null;
        weekday = match[1];
        month = _months.indexOf(match[2]!) + 1;
        day = int.parse(match[3]!.trim());
        hour = int.parse(match[4]!);
        minute = int.parse(match[5]!);
        second = int.parse(match[6]!);
        year = int.parse(match[7]!);
      }
    }
    if (month < 1 ||
        year < 1 ||
        day < 1 ||
        hour > 23 ||
        minute > 59 ||
        second > 59) {
      return null;
    }
    final date = DateTime.utc(year, month, day, hour, minute, second);
    if (date.day != day ||
        date.month != month ||
        date.year != year ||
        ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][date.weekday - 1] !=
            weekday) {
      return null;
    }
    return date;
  }
}
