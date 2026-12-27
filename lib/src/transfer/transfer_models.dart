import 'dart:async';

import '../config.dart';
import '../client.dart';
import '../observability/events.dart';
import 'transfer_source.dart';
import 'transfer_destination.dart';
import '../reliability/retry_after.dart';

enum TransferDirection { upload, download }

enum TransferStatus { started, active, completed, failed, cancelled }

// Upload bytes represent source content read, excluding multipart framing.
// Download bytes represent writes accepted by the destination, including prefix.
final class TransferProgress {
  const TransferProgress({
    required this.direction,
    required this.status,
    required this.transferredBytes,
    this.totalBytes,
    this.attempt = 1,
  });
  final TransferDirection direction;
  final TransferStatus status;
  final int transferredBytes;
  final int? totalBytes;
  final int attempt;
  double? get percentage => totalBytes == null
      ? null
      : totalBytes == 0
      ? (status == TransferStatus.completed ? 100 : 0)
      : (transferredBytes / totalBytes! * 100).clamp(0, 100);
}

typedef TransferProgressCallback = FutureOr<void> Function(TransferProgress);

final class UploadFile {
  UploadFile({
    required this.fieldName,
    required this.source,
    String? filename,
    String? contentType,
  }) : filename = filename ?? source.filename,
       contentType = contentType ?? source.contentType {
    safePartName(fieldName);
    if (this.filename != null) safePartName(this.filename!, filename: true);
    if (this.contentType != null &&
        !RegExp(r'^[A-Za-z0-9!#$&^_.+-]+/[A-Za-z0-9!#$&^_.+-]+$')
            .hasMatch(this.contentType!)) {
      throw ArgumentError('Invalid MIME type');
    }
  }
  final String fieldName;
  final TransferSource source;
  final String? filename, contentType;
  @override
  String toString() => 'UploadFile(redacted)';
}

void safePartName(String value, {bool filename = false}) {
  if (value.isEmpty ||
      value.contains(RegExp(r'[\x00-\x1f\x7f"\\]')) ||
      filename &&
          (value.contains('/') ||
              value.contains(':') ||
              value == '.' ||
              value == '..')) {
    throw ArgumentError('Invalid multipart name');
  }
}

final class UploadRequest<T> {
  UploadRequest({
    required this.path,
    required Iterable<UploadFile> files,
    Map<String, String> fields = const {},
    this.multipart = true,
    this.method = HttpMethod.post,
    this.allowReplay = false,
    this.config,
    this.onProgress,
  }) : files = List.unmodifiable(files),
       fields = Map.unmodifiable(fields) {
    if (this.files.isEmpty ||
        !multipart && (this.files.length != 1 || fields.isNotEmpty)) {
      throw ArgumentError('Invalid upload configuration');
    }
    for (final key in fields.keys) {
      safePartName(key);
    }
    if (![HttpMethod.post, HttpMethod.put, HttpMethod.patch].contains(method)) {
      throw ArgumentError('Unsupported upload method');
    }
  }
  final String path;
  final List<UploadFile> files;
  final Map<String, String> fields;
  final bool multipart, allowReplay;
  final HttpMethod method;
  final RequestConfig<T>? config;
  final TransferProgressCallback? onProgress;
  @override
  String toString() => 'UploadRequest(redacted)';
}

enum RangeIgnoredPolicy { fail, restart }

final class DownloadResume {
  DownloadResume({
    required this.offset,
    this.etag,
    this.lastModified,
    this.lastModifiedIsStrong = false,
    this.expectedTotal,
    this.allowUnvalidated = false,
    this.rangeIgnored = RangeIgnoredPolicy.fail,
  }) {
    if (offset <= 0 ||
        expectedTotal != null && expectedTotal! < offset ||
        etag != null && (!RegExp(r'^"[^"\x00-\x20\x7f]*"$').hasMatch(etag!)) ||
        lastModified != null &&
            (lastModified!.isEmpty ||
                lastModified!.contains(RegExp(r'[\x00-\x1f\x7f]')) ||
                const RetryAfterParser().parse(
                      lastModified,
                      now: DateTime.utc(2000),
                    ) ==
                    null) ||
        etag == null &&
            lastModified != null &&
            !lastModifiedIsStrong &&
            !allowUnvalidated ||
        !allowUnvalidated && etag == null && lastModified == null) {
      throw ArgumentError('Invalid resume configuration or missing validator');
    }
  }
  final int offset;
  final String? etag, lastModified;

  // Consumer assertion that the stored HTTP date is a strong representation validator.
  final bool lastModifiedIsStrong;
  final int? expectedTotal;
  final bool allowUnvalidated;
  final RangeIgnoredPolicy rangeIgnored;
  @override
  String toString() => 'DownloadResume(redacted)';
}

final class DownloadIntegrityContext {
  const DownloadIntegrityContext(this.length, this.openRead);
  final int length;
  final Stream<List<int>> Function() openRead;
}

final class DownloadRequest {
  DownloadRequest({
    required this.path,
    required this.destination,
    this.config,
    this.resume,
    this.expectedSize,
    this.validateIntegrity,
    this.overwrite = false,
    this.partialPolicy = PartialDownloadPolicy.delete,
    this.onProgress,
  }) {
    if (expectedSize != null && expectedSize! < 0) {
      throw ArgumentError('Invalid expected size');
    }
    if (config?.headers.keys.any(
          (k) => ['range', 'if-range'].contains(k.toLowerCase()),
        ) ??
        false) {
      throw ArgumentError('Use DownloadResume to manage Range');
    }
  }
  final String path;
  final TransferDestination destination;
  final RequestConfig<Object?>? config;
  final DownloadResume? resume;
  final int? expectedSize;
  final FutureOr<bool> Function(DownloadIntegrityContext)? validateIntegrity;
  final bool overwrite;
  final PartialDownloadPolicy partialPolicy;
  final TransferProgressCallback? onProgress;
  @override
  String toString() => 'DownloadRequest(redacted)';
}

final class UploadResult<T> {
  const UploadResult({
    required this.response,
    required this.bytesRead,
    required this.transferId,
  });
  final NetworkResponse<T> response;
  final int bytesRead;
  final String transferId;
}

final class DownloadResult {
  DownloadResult({
    required this.bytesWritten,
    required this.totalSize,
    required this.statusCode,
    required this.resumed,
    required Map<String, List<String>> headers,
    required this.transferId,
  }) : headers = Map.unmodifiable(
         headers.map((k, v) => MapEntry(k, List<String>.unmodifiable(v))),
       );
  final int bytesWritten, totalSize;
  final int? statusCode;
  final bool resumed;
  final Map<String, List<String>> headers;
  final String transferId;
}

// Allowlisted transfer event/metric. Bytes attempted are cumulative across upload
// retries; committedBytes is nonzero only after successful final publication.
final class TransferEvent {
  const TransferEvent({
    required this.transferId,
    required this.direction,
    required this.status,
    required this.bytesAttempted,
    required this.committedBytes,
    required this.attempts,
    required this.duration,
    this.statusCode,
    this.resumed = false,
  });
  final String transferId;
  final TransferDirection direction;
  final TransferStatus status;
  final int bytesAttempted, committedBytes, attempts;
  final Duration duration;
  final int? statusCode;
  final bool resumed;
  Map<String, Object?> toDiagnostics() => {
    'transferId': transferId,
    'direction': direction.name,
    'status': status.name,
    'bytesAttempted': bytesAttempted,
    'committedBytes': committedBytes,
    'attempts': attempts,
    'durationUs': duration.inMicroseconds,
    'statusCode': statusCode,
    'resumed': resumed,
  };
  @override
  String toString() => toDiagnostics().toString();
}

final class TransferObservabilityConfig {
  const TransferObservabilityConfig({
    this.enableLogging = false,
    this.enableMetrics = false,
    this.logger,
    this.metricsObserver,
  });
  final bool enableLogging, enableMetrics;
  final FutureOr<void> Function(TransferEvent)? logger, metricsObserver;
}

void emitTransfer(
  FutureOr<void> Function(TransferEvent)? sink,
  TransferEvent event,
) => deliverSafe(sink, event);
