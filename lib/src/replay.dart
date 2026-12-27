import 'package:dio/dio.dart';

// Internal shared body restrictions for authentication and reliability.
bool isReplayableBody(Object? body, [Set<Object>? ancestors]) {
  if (body is Stream<Object?> || body is FormData || body is MultipartFile) {
    return false;
  }
  if (body is Map<Object?, Object?> || body is Iterable<Object?>) {
    final active = ancestors ?? Set<Object>.identity();
    if (!active.add(body!)) return false;
    final values = body is Map<Object?, Object?>
        ? body.values
        : body as Iterable<Object?>;
    final result = values.every((item) => isReplayableBody(item, active));
    active.remove(body);
    return result;
  }
  return body == null || body is String || body is num || body is bool;
}

Object? snapshotBody(Object? body) {
  if (body is List<int>) return List<int>.unmodifiable(body);
  if (body is List<String>) return List<String>.unmodifiable(body);
  if (body is List<bool>) return List<bool>.unmodifiable(body);
  if (body is List<num>) return List<num>.unmodifiable(body);
  if (body is Map<String, Object?>) {
    return Map<String, Object?>.unmodifiable(
      body.map((key, value) => MapEntry(key, snapshotBody(value))),
    );
  }
  if (body is Map<Object?, Object?>) {
    return Map<Object?, Object?>.unmodifiable(
      body.map((key, value) => MapEntry(key, snapshotBody(value))),
    );
  }
  if (body is Iterable<Object?>) {
    return List<Object?>.unmodifiable(body.map(snapshotBody));
  }
  return body;
}

/// Dio infers JSON from Object?. Keep explicit text requests as text on both
/// the first attempt and any authorized replay.
Future<Response<Object?>> fetchAttempt(Dio dio, RequestOptions options) =>
    options.responseType == ResponseType.plain
    ? dio.fetch<String>(options)
    : dio.fetch<Object?>(options);
