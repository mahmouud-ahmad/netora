import '../reliability/retry_after.dart';

// Private-cache subset. Unknown extensions conservatively prevent storage.
final class CacheControl {
  CacheControl._(this.directives, this.invalid);
  factory CacheControl.parse(String? value) {
    final directives = <String, String?>{};
    if (value == null) return CacheControl._(const {}, false);
    var quoted = false;
    final parts = <String>[];
    var start = 0;
    for (var i = 0; i < value.length; i++) {
      if (value[i] == '"') quoted = !quoted;
      if (value[i] == ',' && !quoted) {
        parts.add(value.substring(start, i));
        start = i + 1;
      }
    }
    parts.add(value.substring(start));
    var invalid =
        quoted || RegExp(r'[\x00-\x08\x0a-\x1f\x7f\\]').hasMatch(value);
    for (final part in parts) {
      final pair = part.trim().split('=');
      final name = pair.first.trim().toLowerCase();
      if (pair.length > 2 ||
          !RegExp(r'^[a-z0-9!#$%&\x27*+.^_`|~-]+$').hasMatch(name) ||
          directives.containsKey(name)) {
        invalid = true;
        continue;
      }
      var argument = pair.length == 2 ? pair[1].trim() : null;
      if (argument != null &&
          argument.startsWith('"') &&
          argument.endsWith('"') &&
          argument.length >= 2) {
        argument = argument.substring(1, argument.length - 1);
      }
      if (argument != null && (argument.isEmpty || argument.contains('"'))) {
        invalid = true;
      }
      directives[name] = argument;
    }
    for (final name in [
      'max-age',
      's-maxage',
      'max-stale',
      'min-fresh',
      'stale-if-error',
      'stale-while-revalidate',
    ]) {
      if (directives.containsKey(name) &&
          seconds(directives[name]) == null &&
          !(name == 'max-stale' && directives[name] == null)) {
        invalid = true;
      }
    }
    for (final name in [
      'no-store',
      'public',
      'must-revalidate',
      'proxy-revalidate',
      'immutable',
      'no-transform',
      'only-if-cached',
    ]) {
      if (directives[name] != null) invalid = true;
    }
    if (directives.containsKey('private') && directives.containsKey('public')) {
      invalid = true;
    }
    return CacheControl._(Map.unmodifiable(directives), invalid);
  }
  final Map<String, String?> directives;
  final bool invalid;
  bool get noStore => invalid || directives.containsKey('no-store');
  bool get noCache => directives.containsKey('no-cache');
  bool get mustRevalidate => directives.containsKey('must-revalidate');
  int? get maxAge => seconds(directives['max-age']);
  bool get unsupported => directives.keys.any(
    (name) => !{
      'no-store',
      'no-cache',
      'private',
      'public',
      'max-age',
      'must-revalidate',
      's-maxage',
      'proxy-revalidate',
      'immutable',
      'no-transform',
      'stale-if-error',
      'stale-while-revalidate',
      'max-stale',
      'min-fresh',
      'only-if-cached',
    }.contains(name),
  );
  static int? seconds(String? value) {
    if (value == null || !RegExp(r'^\d+$').hasMatch(value)) return null;
    final normalized = value.replaceFirst(RegExp(r'^0+'), '');
    if (normalized.isEmpty) return 0;
    if (normalized.length > 20) return 2147483648;
    final number = BigInt.parse(normalized);
    return number > BigInt.from(2147483648) ? 2147483648 : number.toInt();
  }
}

DateTime? cacheHttpDate(String? value, DateTime now) =>
    const RetryAfterParser().parseDate(value, now: now);

// Received age includes apparent age, Age and time spent obtaining the response.
(DateTime, Duration)? cacheFreshness({
  required Map<String, List<String>> headers,
  required DateTime sentAt,
  required DateTime receivedAt,
  required Duration ttl,
  required Duration? ttlLimit,
}) {
  String? header(String name) {
    final values = headers[name];
    return values == null
        ? null
        : values.length == 1
        ? values.single
        : null;
  }

  final cc = CacheControl.parse(headers['cache-control']?.join(','));
  if (cc.noStore || cc.unsupported) return null;
  final dateText = header('date'),
      expiresText = header('expires'),
      ageText = header('age');
  final date = cacheHttpDate(dateText, receivedAt);
  final expires = cacheHttpDate(expiresText, receivedAt);
  final age = CacheControl.seconds(ageText);
  if (headers.containsKey('date') && date == null ||
      headers.containsKey('expires') && expires == null ||
      headers.containsKey('age') && age == null) {
    return null;
  }
  var lifetime = cc.maxAge != null
      ? Duration(seconds: cc.maxAge!)
      : expires != null
      ? expires.difference(date ?? receivedAt)
      : ttl;
  if (lifetime.isNegative) lifetime = Duration.zero;
  const limit = Duration(seconds: 2147483648);
  if (lifetime > limit) lifetime = limit;
  if (ttlLimit != null && ttlLimit < lifetime) lifetime = ttlLimit;
  final apparent = date == null || receivedAt.isBefore(date)
      ? Duration.zero
      : receivedAt.difference(date);
  final delay = receivedAt.isBefore(sentAt)
      ? Duration.zero
      : receivedAt.difference(sentAt);
  final corrected = Duration(seconds: age ?? 0) + delay;
  final computedAge = apparent > corrected ? apparent : corrected;
  final currentAge = computedAge > limit ? limit : computedAge;
  return (receivedAt.add(lifetime - currentAge), currentAge);
}
