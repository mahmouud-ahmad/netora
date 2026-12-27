import 'dart:async';
import 'dart:convert';
import 'dart:io';

// Focused local-only browser harness. No external endpoint or fixed port.
Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final started = Completer<void>(), released = Completer<void>();
  final counts = <String, int>{};
  var preflights = 0;
  String? conditional, origin;
  final failures = <Object>[];
  final handlers = <Future<void>>[];
  final subscription = server.listen((request) {
    final work = () async {
      final response = request.response;
      final path = request.uri.path;
      try {
        response.headers.set('Cache-Control', 'no-store');
        if (path != '/denied') {
          response.headers.set('Access-Control-Allow-Origin', '*');
          response.headers.set('Access-Control-Allow-Methods', 'GET, OPTIONS');
          response.headers.set(
            'Access-Control-Allow-Headers',
            'If-None-Match, Content-Type, Cache-Control',
          );
          response.headers.set(
            'Access-Control-Expose-Headers',
            'ETag, Cache-Control',
          );
        }
        if (request.method == 'OPTIONS') {
          preflights++;
          response.statusCode = 204;
        } else if (path == '/conditional') {
          conditional = request.headers.value('if-none-match');
          origin = request.headers.value('origin');
          response.statusCode = conditional == 'W/"local-v1"' ? 304 : 412;
          response.headers.set('ETag', 'W/"local-v1"');
        } else if (path == '/redirect') {
          response.statusCode = 302;
          response.headers.set('Location', '/value?id=redirected');
        } else {
          if (path == '/slow') {
            started.complete();
            await released.future;
          } else if (path == '/wait-started') {
            await started.future;
          } else if (path == '/release') {
            if (!released.isCompleted) released.complete();
          }
          response.headers.contentType = ContentType.json;
          if (path == '/stats') {
            response.write(
              jsonEncode({
                'preflights': preflights,
                'conditional': conditional,
                'origin': origin,
              }),
            );
          } else {
            final id = request.uri.queryParameters['id'] ?? path;
            final count = counts.update(id, (n) => n + 1, ifAbsent: () => 1);
            if (path == '/value') {
              response.headers.set('Cache-Control', 'max-age=60');
            }
            response.write(jsonEncode({'id': id, 'count': count}));
          }
        }
        await response.close();
      } catch (error) {
        // The cancelled XHR may close its socket before the gated reply.
        if (path != '/slow') failures.add(error);
      }
    }();
    handlers.add(work);
  });
  try {
    final process = await Process.start(Platform.resolvedExecutable, [
      'test',
      'test/cache_xhr_browser_test.dart',
      '--platform',
      'chrome',
      '--reporter',
      'expanded',
      '--dart2js-args=-DCACHE_AUDIT_SERVER=http://127.0.0.1:${server.port}',
    ], workingDirectory: Directory.current.path);
    final output = stdout.addStream(process.stdout);
    final errors = stderr.addStream(process.stderr);
    final result = await process.exitCode;
    await Future.wait([output, errors]);
    exitCode = result;
    if (failures.isNotEmpty) {
      stderr.writeln('Local HTTP harness failures: ${failures.length}');
      exitCode = 1;
    }
  } finally {
    if (!released.isCompleted) released.complete();
    if (!started.isCompleted) started.complete();
    await server.close(force: true);
    await subscription.cancel();
    await Future.wait(handlers);
  }
}
