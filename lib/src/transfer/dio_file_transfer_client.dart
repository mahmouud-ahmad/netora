import 'dart:async';

import 'package:dio/dio.dart';

import '../auth/contracts.dart';
import '../auth/interceptor.dart';
import '../config.dart';
import '../dio_client.dart';
import '../errors.dart';
import '../observability/events.dart';
import '../observability/measurement.dart';
import '../reliability/retry.dart';
import '../timing.dart';
import 'execution.dart';
import 'file_transfer_client.dart';
import 'transfer_destination.dart';
import 'transfer_errors.dart';
import 'transfer_models.dart';
import 'transfer_source.dart';
import 'write_session.dart' show StagedWriteSession;

// Composition over the existing logical runner. Mid-stream failures are terminal;
// retry never repeats destination writes. Resume is a separate validated request.
final class DioFileTransferClient implements FileTransferClient {
  DioFileTransferClient({
    NetworkConfig? config,
    Dio? dio,
    AuthenticationConfig? authentication,
    RetryConfig? retry,
    ObservabilityConfig observability = const ObservabilityConfig(),
    this.transferObservability = const TransferObservabilityConfig(),
    MonotonicClock? clock,
    DioErrorMapper errorMapper = const DioErrorMapper(),
  }) : _clock = clock ?? StopwatchClock(),
       _ownsClient = true,
       _client = DioApiClient(
         config: config,
         dio: dio,
         authentication: authentication,
         retry: retry,
         observability: observability,
         clock: clock,
         errorMapper: errorMapper,
       );
  DioFileTransferClient.usingClient(
    DioApiClient client, {
    this.transferObservability = const TransferObservabilityConfig(),
    MonotonicClock? clock,
  }) : _client = client,
       _clock = clock ?? StopwatchClock(),
       _ownsClient = false;
  final DioApiClient _client;
  final bool _ownsClient;
  final MonotonicClock _clock;
  final TransferObservabilityConfig transferObservability;
  bool _closed = false;

  @override
  Future<UploadResult<T>> upload<T>(UploadRequest<T> request) async {
    if (_closed) throw StateError('Transfer client is closed');
    final state = _TransferState(
      TransferDirection.upload,
      transferObservability,
      _clock,
      request.onProgress,
    );
    final settings = request.config ?? RequestConfig<T>();
    final metadata = Map<String, Object?>.of(settings.metadata);
    final previousAuth =
        metadata[authRequestSettingsKey] as AuthRequestSettings? ??
        const AuthRequestSettings();
    final previousRetry =
        metadata[retryRequestSettingsKey] as RetryRequestSettings?;
    final replay =
        request.allowReplay &&
        previousAuth.allowReplay != false &&
        previousRetry?.allowReplay != false;
    metadata[authRequestSettingsKey] = AuthRequestSettings(
      mode: previousAuth.mode,
      allowRefresh: previousAuth.allowRefresh,
      allowReplay: replay,
      overwriteAuthorization: previousAuth.overwriteAuthorization,
    );
    metadata[retryRequestSettingsKey] = RetryRequestSettings(
      allowReplay: replay,
      config: replay ? previousRetry?.config : RetryConfig(),
    );
    final lengths = <int?>[];
    final transfer = TransferExecution(
      replayable: replay,
      prepare: (options, control) async {
        if (request.allowReplay &&
            request.files.any((f) => !f.source.replayable)) {
          throw const TransferException(TransferFailure.unsupportedSource);
        }
        for (final file in request.files) {
          control.check();
          lengths.add(
            await control.wait(
              transferIo(TransferFailure.source, file.source.contentLength),
            ),
          );
        }
        if (request.multipart && lengths.any((n) => n == null)) {
          throw const TransferException(TransferFailure.unsupportedSource);
        }
        state.total = lengths.any((n) => n == null)
            ? null
            : lengths.fold<int>(0, (a, b) => a + b!);
        if (!request.multipart) {
          options.headers = {
            for (final entry in options.headers.entries)
              if (entry.key.toLowerCase() != Headers.contentLengthHeader)
                entry.key: entry.value,
          };
          if (lengths.single != null) {
            options.headers[Headers.contentLengthHeader] = lengths.single;
          }
        }
      },
      buildBody: (control) async {
        state.attempts++;
        state.current = 0;
        if (!request.multipart) {
          return _read(
            request.files.single.source,
            lengths.single,
            control,
            state,
          );
        }
        final form = FormData();
        form.fields.addAll(request.fields.entries);
        for (var i = 0; i < request.files.length; i++) {
          final file = request.files[i];
          form.files.add(
            MapEntry(
              file.fieldName,
              MultipartFile.fromStream(
                () => _read(file.source, lengths[i], control, state),
                lengths[i]!,
                filename: file.filename,
                contentType: file.contentType == null
                    ? null
                    : DioMediaType.parse(file.contentType!),
              ),
            ),
          );
        }
        return form;
      },
    );
    state.emit(TransferStatus.started);
    try {
      final response = await executeTransfer<T>(
        _client,
        request.method,
        request.path,
        RequestConfig<T>(
          headers: settings.headers,
          queryParameters: settings.queryParameters,
          metadata: metadata,
          cancellation: settings.cancellation,
          sendTimeout: settings.sendTimeout,
          receiveTimeout: settings.receiveTimeout,
          decoder: settings.decoder,
          responseType: settings.responseType,
          contentType: request.multipart
              ? 'multipart/form-data'
              : request.files.single.contentType ?? 'application/octet-stream',
          followRedirects: false,
          maxRedirects: settings.maxRedirects,
          validateStatus: settings.validateStatus,
          onSendProgress: settings.onSendProgress,
          onReceiveProgress: settings.onReceiveProgress,
        ),
        transfer,
      );
      state.statusCode = response.statusCode;
      state.committed = state.current;
      state.emit(TransferStatus.completed);
      return UploadResult(
        response: response,
        bytesRead: state.current,
        transferId: state.id,
      );
    } catch (error) {
      state.fail(error);
      rethrow;
    }
  }

  Stream<List<int>> _read(
    TransferSource source,
    int? length,
    TransferControl control,
    _TransferState state,
  ) async* {
    StreamIterator<List<int>>? reader;
    var count = 0;
    Object? primaryFailure;
    StackTrace? primaryTrace;
    try {
      control.check();
      reader = StreamIterator(source.openRead());
      while (await control.wait(reader.moveNext())) {
        final chunk = reader.current;
        if (chunk.any((b) => b < 0 || b > 255)) {
          throw const TransferException(TransferFailure.source);
        }
        count += chunk.length;
        if (length != null && count > length) {
          throw const TransferException(TransferFailure.source);
        }
        state.current += chunk.length;
        state.attempted += chunk.length;
        state.emit(TransferStatus.active);
        control.check();
        yield chunk;
      }
      if (length != null && count != length) {
        throw const TransferException(TransferFailure.source);
      }
    } catch (error, trace) {
      primaryFailure = error is Error || error is NetworkException
          ? error
          : TransferException(
              TransferFailure.source,
              cause: error,
              stackTrace: trace,
            );
      primaryTrace = trace;
      Error.throwWithStackTrace(primaryFailure, trace);
    } finally {
      try {
        await reader?.cancel();
      } catch (cleanup) {
        throw TransferCleanupException(
          primaryFailure: primaryFailure,
          cleanupFailures: [cleanup],
          trace: primaryTrace,
        );
      }
    }
  }

  @override
  Future<DownloadResult> download(DownloadRequest request) async {
    if (_closed) throw StateError('Transfer client is closed');
    final state = _TransferState(
      TransferDirection.download,
      transferObservability,
      _clock,
      request.onProgress,
    );
    final settings = request.config ?? RequestConfig<Object?>();
    final transfer = TransferExecution(
      replayable: true,
      streamResponse: true,
      prepare: (options, control) async {
        // Encoded ranges cannot be safely reconciled with local unencoded bytes.
        options.headers = {...options.headers, 'Accept-Encoding': 'identity'};
        final resume = request.resume;
        if (resume != null) {
          options.headers['Range'] = 'bytes=${resume.offset}-';
          final validator =
              resume.etag ??
              (resume.lastModifiedIsStrong ? resume.lastModified : null);
          if (validator != null) options.headers['If-Range'] = validator;
        }
      },
      buildBody: (_) async {
        state.attempts++;
        return null;
      },
      consume: (response, control) =>
          _consumeDownload(request, response, control, state),
    );
    state.emit(TransferStatus.started);
    try {
      final response = await executeTransfer<DownloadResult>(
        _client,
        HttpMethod.get,
        request.path,
        RequestConfig<DownloadResult>(
          headers: settings.headers,
          queryParameters: settings.queryParameters,
          metadata: settings.metadata,
          cancellation: settings.cancellation,
          sendTimeout: settings.sendTimeout,
          receiveTimeout: settings.receiveTimeout,
          followRedirects: false,
          validateStatus: (s) =>
              s == 200 || s == 206 || s == 416 && request.resume != null,
        ),
        transfer,
      );
      state.statusCode = response.statusCode;
      state.emit(TransferStatus.completed);
      return response.data!;
    } catch (error) {
      state.fail(error);
      rethrow;
    }
  }

  Future<DownloadResult> _consumeDownload(
    DownloadRequest request,
    Response<Object?> response,
    TransferControl control,
    _TransferState state,
  ) async {
    final body = response.data as ResponseBody;
    final reader = StreamIterator<List<int>>(body.stream);
    // Start the pull subscription before storage awaits. It pauses after one
    // chunk, propagating backpressure through Dio during prefix copying.
    var next = reader.moveNext();
    next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    TransferWriteSession? destination;
    var finalized = false;
    var discard = false;
    Object? primaryFailure;
    StackTrace? primaryTrace;
    try {
      control.check();
      final plan = _negotiate(request, response);
      if (response.statusCode != 416) {
        (response.requestOptions.extra[transferExecutionKey]
                as TransferExecution)
            .openResponses();
      }
      state.statusCode = response.statusCode;
      state.resumed = plan.offset > 0;
      state.current = plan.offset;
      state.total = plan.total;
      destination = await transferIo(
        TransferFailure.destination,
        () => request.destination.begin(
          offset: plan.offset,
          overwrite: request.overwrite,
          partialPolicy: request.partialPolicy,
        ),
      );
      control.check();
      var received = 0;
      while (response.statusCode != 416 && await control.wait(next)) {
        control.check();
        final chunk = reader.current;
        if (plan.bodyLength != null &&
            received + chunk.length > plan.bodyLength!) {
          discard = true;
          throw const TransferException(TransferFailure.integrity);
        }
        await transferIo(
          TransferFailure.destination,
          () => destination!.write(chunk),
        );
        received += chunk.length;
        state.current += chunk.length;
        state.attempted += chunk.length;
        control.check();
        state.emit(TransferStatus.active);
        next = reader.moveNext();
      }
      if (plan.bodyLength != null && received != plan.bodyLength ||
          plan.total != null && state.current != plan.total ||
          request.expectedSize != null &&
              state.current != request.expectedSize) {
        discard = true;
        throw const TransferException(TransferFailure.integrity);
      }
      final validator = request.validateIntegrity;
      if (validator != null) {
        // A throwing validator also leaves the staged bytes untrusted.
        discard = true;
        if (!await validator(
          DownloadIntegrityContext(state.current, destination!.openRead),
        )) {
          throw const TransferException(TransferFailure.integrity);
        }
        discard = false;
      }
      control.check();
      await transferIo(
        TransferFailure.destination,
        () => destination!.commit(control.check),
      );
      control.check();
      finalized = true;
      state.committed = state.current;
      return DownloadResult(
        bytesWritten: received,
        totalSize: state.current,
        statusCode: response.statusCode,
        resumed: state.resumed,
        headers: response.headers.map,
        transferId: state.id,
      );
    } catch (error, trace) {
      primaryFailure = error is DioException
          ? const DioErrorMapper().map(error, trace)
          : error;
      primaryTrace = trace;
      Error.throwWithStackTrace(primaryFailure, trace);
    } finally {
      final cleanupFailures = <Object>[];
      try {
        await reader.cancel();
      } catch (error) {
        cleanupFailures.add(error);
      }
      if (!finalized && destination != null) {
        try {
          if (discard && destination is StagedWriteSession) {
            await destination.abort(discard: true);
          } else {
            await destination.abort();
          }
        } catch (error) {
          cleanupFailures.add(error);
        }
      }
      if (cleanupFailures.isNotEmpty) {
        throw TransferCleanupException(
          primaryFailure: primaryFailure,
          cleanupFailures: cleanupFailures,
          trace: primaryTrace,
        );
      }
    }
  }

  _DownloadPlan _negotiate(
    DownloadRequest request,
    Response<Object?> response,
  ) {
    String? header(String name) => response.headers.value(name);
    final encoding = header('content-encoding');
    if (encoding != null && encoding.toLowerCase() != 'identity') {
      throw const TransferException(TransferFailure.resume);
    }
    final contentLength = header('content-length');
    final length = contentLength == null ? null : int.tryParse(contentLength);
    if (contentLength != null && (length == null || length < 0)) {
      throw const TransferException(TransferFailure.integrity);
    }
    final resume = request.resume;
    final status = response.statusCode;
    if (resume != null && status != 200) {
      if (resume.etag != null && header('etag') != resume.etag ||
          resume.lastModified != null &&
              header('last-modified') != resume.lastModified) {
        throw const TransferException(TransferFailure.resume);
      }
    }
    if (status == 200) {
      if (resume != null && resume.rangeIgnored == RangeIgnoredPolicy.fail) {
        throw const TransferException(TransferFailure.resume);
      }
      return _DownloadPlan(0, length, length);
    }
    if (status == 416) {
      final match = RegExp(r'^bytes \*/(\d+)$')
          .firstMatch(header('content-range') ?? '');
      final total = match == null ? null : int.tryParse(match[1]!);
      if (resume == null ||
          total != resume.offset ||
          resume.expectedTotal != null && total != resume.expectedTotal) {
        throw const TransferException(TransferFailure.resume);
      }
      return _DownloadPlan(resume.offset, total, 0);
    }
    final match = RegExp(r'^bytes (\d+)-(\d+)/(\d+|\*)$')
        .firstMatch(header('content-range') ?? '');
    if (match == null) throw const TransferException(TransferFailure.resume);
    final start = int.tryParse(match[1]!),
        end = int.tryParse(match[2]!),
        total = match[3] == '*'
            ? resume?.expectedTotal ?? request.expectedSize
            : int.tryParse(match[3]!);
    if (start == null ||
        end == null ||
        total == null ||
        start != (resume?.offset ?? 0) ||
        end < start ||
        end >= total ||
        length != null && length != end - start + 1 ||
        resume?.expectedTotal != null && total != resume!.expectedTotal) {
      throw const TransferException(TransferFailure.resume);
    }
    return _DownloadPlan(start, total, end - start + 1);
  }

  @override
  void close({bool force = false}) {
    if (_closed) return;
    _closed = true;
    if (_ownsClient) _client.close(force: force);
  }
}

final class _DownloadPlan {
  const _DownloadPlan(this.offset, this.total, this.bodyLength);
  final int offset;
  final int? total, bodyLength;
}

final class _TransferState {
  _TransferState(this.direction, this.config, this.clock, this.progress)
    : started = sampleTime(clock);
  final String id = generateCorrelationId();
  final TransferDirection direction;
  final TransferObservabilityConfig config;
  final MonotonicClock clock;
  final Duration? started;
  final TransferProgressCallback? progress;
  int attempted = 0, committed = 0, current = 0, attempts = 0;
  int? total, statusCode;
  bool resumed = false;
  void emit(TransferStatus status) {
    deliverSafe(
      progress,
      TransferProgress(
        direction: direction,
        status: status,
        transferredBytes: current,
        totalBytes: total,
        attempt: attempts,
      ),
    );
    final event = TransferEvent(
      transferId: id,
      direction: direction,
      status: status,
      bytesAttempted: attempted,
      committedBytes: committed,
      attempts: attempts,
      duration: observedDuration(clock, started),
      statusCode: statusCode,
      resumed: resumed,
    );
    if (config.enableLogging) emitTransfer(config.logger, event);
    if (config.enableMetrics &&
        status != TransferStatus.active &&
        status != TransferStatus.started) {
      emitTransfer(config.metricsObserver, event);
    }
  }

  void fail(Object error) {
    committed = 0;
    if (error is NetworkException) statusCode = error.statusCode ?? statusCode;
    while (error is TransferCleanupException && error.primaryFailure != null) {
      error = error.primaryFailure!;
    }
    emit(
      error is RequestCancelledException || error is SessionChangedException
          ? TransferStatus.cancelled
          : TransferStatus.failed,
    );
  }
}
