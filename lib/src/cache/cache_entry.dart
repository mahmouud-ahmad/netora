import 'dart:convert';
import 'dart:typed_data';

import '../observability/events.dart';
import 'cache_control.dart';

enum CachePayloadType { json, text, bytes, empty }

// Serialized data rather than retained consumer objects. Version 1 is portable.
final class CacheEntry {
  CacheEntry({
    required this.key,
    required this.resourceKey,
    required this.scope,
    required this.payload,
    required this.payloadType,
    required this.statusCode,
    required Map<String, List<String>> headers,
    required this.storedAt,
    required this.freshUntil,
    required this.noCache,
    required this.mustRevalidate,
    Iterable<String> vary = const [],
    this.version = 1,
    String? validationId,
    this.initialAge = Duration.zero,
  }) : validationId = validationId ?? generateCorrelationId(),
       headers = Map.unmodifiable(
         headers.map(
           (k, v) => MapEntry(k.toLowerCase(), List<String>.unmodifiable(v)),
         ),
       ),
       vary = List.unmodifiable(vary) {
    if (version != 1 ||
        statusCode != 200 ||
        key.isEmpty ||
        resourceKey.isEmpty ||
        scope.isEmpty ||
        initialAge.isNegative ||
        initialAge > const Duration(seconds: 2147483648) ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(this.validationId) ||
        payloadType == CachePayloadType.empty && payload.isNotEmpty) {
      throw ArgumentError('Invalid cache entry');
    }
    if (headers.keys.any((h) => !cacheHeaderNames.contains(h.toLowerCase())) ||
        headers.keys.map((h) => h.toLowerCase()).toSet().length !=
            headers.length) {
      throw ArgumentError('Unsafe cache headers');
    }
    final control = CacheControl.parse(
      this.headers['cache-control']?.join(','),
    );
    if (control.noStore ||
        control.unsupported ||
        control.noCache != noCache ||
        control.mustRevalidate != mustRevalidate) {
      throw ArgumentError('Invalid cache restrictions');
    }
    // Verify the serialized payload on construction, including persistent reads.
    decodePayload();
  }
  final int version, statusCode;
  final String key, resourceKey, scope, payload;
  final String validationId;
  final Duration initialAge;
  final CachePayloadType payloadType;
  final Map<String, List<String>> headers;
  final DateTime storedAt, freshUntil;
  final bool noCache, mustRevalidate;
  final List<String> vary;
  bool isFresh(DateTime now) =>
      !noCache && !now.isBefore(storedAt) && now.isBefore(freshUntil);
  Object? decodePayload() => switch (payloadType) {
    CachePayloadType.json => jsonDecode(payload),
    CachePayloadType.text => payload,
    CachePayloadType.bytes => Uint8List.fromList(base64Decode(payload)),
    CachePayloadType.empty => null,
  };
  int get sizeBytes => utf8.encode(jsonEncode(toJson())).length;
  Map<String, Object?> toJson() => {
    'version': version,
    'validationId': validationId,
    'initialAgeUs': initialAge.inMicroseconds,
    'key': key,
    'resourceKey': resourceKey,
    'scope': scope,
    'payload': payload,
    'payloadType': payloadType.name,
    'statusCode': statusCode,
    'headers': headers,
    'storedAt': storedAt.toUtc().toIso8601String(),
    'freshUntil': freshUntil.toUtc().toIso8601String(),
    'noCache': noCache,
    'mustRevalidate': mustRevalidate,
    'vary': vary,
  };
  factory CacheEntry.fromJson(Map<String, Object?> json) => CacheEntry(
    version: json['version'] as int,
    validationId: json['validationId'] as String,
    initialAge: Duration(microseconds: json['initialAgeUs'] as int),
    key: json['key'] as String,
    resourceKey: json['resourceKey'] as String,
    scope: json['scope'] as String,
    payload: json['payload'] as String,
    payloadType: CachePayloadType.values.byName(json['payloadType'] as String),
    statusCode: json['statusCode'] as int,
    headers: (json['headers'] as Map).map(
      (k, v) => MapEntry(k as String, List<String>.from(v as List)),
    ),
    storedAt: DateTime.parse(json['storedAt'] as String).toUtc(),
    freshUntil: DateTime.parse(json['freshUntil'] as String).toUtc(),
    noCache: json['noCache'] as bool,
    mustRevalidate: json['mustRevalidate'] as bool,
    vary: List<String>.from(json['vary'] as List),
  );
  @override
  String toString() => 'CacheEntry(version: $version, bytes: $sizeBytes)';
}

const cacheHeaderNames = {
  'cache-control',
  'date',
  'age',
  'expires',
  'etag',
  'last-modified',
  'vary',
  'content-type',
  'content-language',
};
