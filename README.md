# netora

A pure Dart networking library with transport-independent contracts and a Dio
implementation. Suitable for Dart and Flutter consumers without a Flutter SDK
dependency. Phase 1 provides GET, POST, PUT, PATCH, DELETE and HEAD, immutable
settings, typed decoding, response metadata, centralized failures and cancellation.
Phase 2 adds optional authentication, consumer-owned token storage, single-flight
refresh, safe replay and generation-protected session lifecycle.
Phase 3 adds independently optional retry, rate-limit handling, safe structured
events, correlation headers and monotonic metrics. Phase 4 adds optional streaming
uploads/downloads, portable storage contracts, progress, validated resume and
integrity checks. Phase 5 adds optional private HTTP caching and offline read fallback.
Retry, logging and caching stay disabled by default. Current version: 0.5.0.

Requires Dart >=3.13.0 <4.0.0. Development uses Dart 3.13.5 and Dio 5.11.1.
Licensing remains undecided: no license grant is established. Publication is
disabled until licensing and package publication metadata are established.

## Installation and quick start

In a consuming project's pubspec.yaml, add a local dependency:

```yaml
dependencies:
  netora:
    path: ../netora
```

```dart
import 'package:netora/netora.dart';

Future<void> main() async {
  final ApiClient client = DioApiClient(
    config: NetworkConfig(baseUrl: 'https://example.com/api/'),
  );
  try {
    final response = await client.get<Map<String, Object?>>('items/1');
    print(response.data);
  } on NetworkException catch (error) {
    print(error.message);
  } finally {
    client.close();
  }
}
```

## Client and request configuration

Server failures (HTTP 500–599) carry the English message
`The server is currently unavailable. Please try again later.`
Connection failures instead ask the user to check their internet connection;
timeouts report that the server is taking too long to respond. Neither proves
that the server is down. Existing exception types and diagnostic status codes
are preserved. `NetworkAvailability.messageFor(error)` exposes these safe
messages to UI layers that otherwise replace network errors with generic text.
It returns null for authentication, validation, cancellation, and other failures.
Availability is evaluated on each actual request; there is no extra preflight
request or latched outage state to prevent a later retry from recovering.
Pass `onAvailabilityIssue` for typed failures or `onAvailabilityFailure` for English messages to `DioApiClient` to display a global user notice
even when a screen catches the request failure. The callback receives the safe
English message after final failure; callback errors cannot replace the request
failure. The consuming app owns presentation and duplicate-notice suppression.

```dart
final defaults = NetworkConfig(
  baseUrl: 'https://example.com/',
  timeouts: TimeoutConfig(connect: Duration(seconds: 10)),
  headers: {'Accept': 'application/json'},
  followRedirects: true,
  maxRedirects: 3,
);
final client = DioApiClient(config: defaults);
final response = await client.get<List<Object?>>(
  '/items',
  config: RequestConfig(
    queryParameters: {'page': 2},
    headers: {'X-Request-ID': 'example'},
    receiveTimeout: Duration(seconds: 5),
    metadata: {'operation': 'list'},
  ),
);
final created = await client.post<Map<String, Object?>>(
  '/items',
  config: RequestConfig(body: {'name': 'Example'}),
);
client.close();
```

Request settings override client defaults. Headers merge case-insensitively;
request values win. Maps are unmodifiable shallow snapshots; callers own nested
values and body objects. Query parameters are per request; metadata is Dio extra
data for extensions. Relative URLs use Dio resolution; absolute URLs override
the base URL. Zero timeouts disable the corresponding timeout; null request
timeouts inherit defaults. Connect timeout is client-level because Dio Options
does not provide a per-request connection timeout. Redirect behavior depends on
the adapter (browser restrictions still apply).

NetworkConfig.copyWith creates a new configuration. clearStatusValidator restores
the default acceptance policy. By default Dio accepts 200–299 statuses. An explicit
validateStatus can accept other statuses, which then return normal responses.

## Typed decoding and response expectations

```dart
final id = await client.get<int>(
  '/items/1',
  config: RequestConfig(
    decoder: (data) => (data as Map<String, Object?>)['id'] as int,
  ),
);
final text = await client.get<String>(
  '/message', config: RequestConfig(responseType: NetworkResponseType.text),
);
final bytes = await client.get<List<int>>(
  '/binary', config: RequestConfig(responseType: NetworkResponseType.bytes),
);
```

JSON objects can be requested as Map<String, Object?> and JSON arrays as
List<Object?>. Without a decoder, the data must match T; a mismatch propagates
TypeError. NetworkResponse<T>.data is nullable: empty JSON/204 responses retain
null. Text follows Dio's plain response semantics (empty text is an empty string).
Decoders receive Object?, including null, and their exceptions propagate unchanged;
they are not reclassified as transport failures. Response fields include statusCode,
statusMessage, immutable headers and the dispatched requestUrl (including query).
requestUrl represents the original request, not a final redirect destination.

## Errors and backend parsing

Only DioException is mapped. Authentication-policy programming errors are bridged
through Dio and rethrown unchanged instead of becoming transport failures.
Connection failure does not imply the device is
offline. Separate exceptions represent connect/send/receive timeouts, certificate
failures, transformation timeouts, cancellation and unknown transport failures. Rejected HTTP responses
map to BadResponseException or subclasses: 401 UnauthorizedException, 403
ForbiddenException, 404 NotFoundException, 422 ValidationException, and 500–599
ServerException. HTTP 400 is generic unless explicitly configured as validation.
An accepted HTTP status remains a NetworkResponse; a rejected status is an
exception. Exceptions preserve the Dio cause and caught stack trace.

```dart
class BackendParser implements ErrorResponseParser {
  @override
  ParsedError parse(Object? body, int? statusCode) {
    if (body is! Map<String, Object?>) return const ParsedError();
    return ParsedError(
      message: body['message'] is String ? body['message'] as String : null,
      details: body['errors'],
    );
  }
}

final client = DioApiClient(
  config: NetworkConfig(baseUrl: 'https://example.com/'),
  errorMapper: DioErrorMapper(
    parser: BackendParser(), validationStatuses: const {400, 422},
  ),
);
```

Default error messages expose no backend body. Mapped parser messages and JSON-like
details redact known credentials from request headers, URL credentials/query values,
and credential fields in request/response bodies and parser details. This is a
best-effort safeguard; parsers must still avoid disclosing unrecognized secrets or
custom object values. Parser errors propagate unchanged.

Exception `toString()` includes only the exception type and optional status.
Use `error.toDiagnostics()` for safe JSON serialization: it includes type and
status only. The package emits no debug logs. Diagnostic exception URLs omit
credentials, queries and fragments; paths remain visible. Original causes retain
the complete Dio error for explicit inspection and may contain secrets. Do not
serialize causes, details or raw URLs into logs; the safe diagnostic method
deliberately excludes them. Response metadata is raw application data, not a safe
logging payload. Invalid configuration errors never echo the rejected base URL.

## Cancellation

```dart
final cancellation = RequestCancellation();
final pending = client.get<Object?>(
  '/slow', config: RequestConfig(cancellation: cancellation),
);
cancellation.cancel();
try {
  await pending;
} on RequestCancelledException {
  print('Cancelled');
}
```

Signals are one-shot and idempotent. Already cancelled signals fail before
dispatch. Cancellation while pending yields RequestCancelledException; listeners
are removed on success or failure. Cancel after completion does not change a
completed result. Use separate signals for independent requests; a shared signal
cancels all its subscribed requests. Cancellation races follow Dio semantics.
The client also checks cancellation before and after final decoding. A decoder
that requests cancellation cannot return a successful logical result; its own
thrown exception still propagates unchanged. Session-bound results are checked
at the same boundaries, while public requests remain independent.
If a custom subscription throws, remaining subscribers still receive cancellation;
the first error is rethrown with its stack trace after all callbacks run.

## Injection and architecture

Inject ApiClient into repositories/services, register it with GetIt, or expose it
through a Riverpod provider or Bloc constructor. No DI framework is required.
Another transport extends ApiClient and implements request and close; convenience
methods are inherited. Owned Dio transports are closed by the client; injected
Dio remains caller-owned. close is idempotent and prevents further client use.
Closing a client borrowing Dio does not close that Dio or affect other clients
sharing it, even with `force: true`. Already dispatched borrowed requests continue;
the caller controls the shared transport's shutdown. Closing an owning client
delegates graceful/forced transport shutdown to Dio. New requests on either kind
of closed client fail with StateError.

For transport customization, import Dio in the composition layer:

```dart
final dio = createDio(NetworkConfig(baseUrl: 'https://example.com/'));
// Configure dio.interceptors or dio.httpClientAdapter here.
final ApiClient client = DioApiClient(dio: dio);
// On disposal: client.close(); dio.close();
```

Supply either config or dio, not both. An injected Dio's existing settings are
the defaults; request overrides never mutate its BaseOptions. Interceptors may
intentionally alter requests. Optional authentication is described below. The
dedicated transfer interface reuses logical execution without adding file methods
to ApiClient.

Source responsibilities: client.dart defines contracts/responses, config.dart
defines settings, cancellation.dart defines independent signals, errors.dart
maps failures, and dio_client.dart adapts the transport. Public entry point:
lib/netora.dart. No backend envelope or business model is imposed.

## Validation and offline example

```sh
dart pub get
dart format .
dart analyze
dart test
dart run example/main.dart
dart run example/authentication.dart
dart run example/reliability.dart
dart run example/file_transfer.dart
dart run example/caching.dart
```

Tests use a fake HttpClientAdapter while exercising Dio's actual transformation,
status validation and cancellation pipeline. The executable example also uses an
offline transport: no network, credentials or live server are needed.

## Remaining scope limitations

No connectivity monitoring, pagination,
backend envelopes, Flutter UI or state management integrations are implemented.
ApiClient binary responses are buffered; FileTransferClient streams downloads. These
are deliberate scope boundaries. General retry and authentication replay have
separate bounded counters.

## Optional authentication setup

No authentication code runs unless explicitly configured. Existing Phase 1 setup
and ApiClient signatures remain unchanged. All types use the public package import.

```dart
final session = AuthSession(tokenProvider: secureTokens);
final authentication = AuthenticationConfig(
  session: session,
  refreshHandler: backendRefreshHandler, // Optional for access-token-only use.
);
final client = DioApiClient(
  config: NetworkConfig(baseUrl: 'https://api.example.com'),
  authentication: authentication,
);
```

`secureTokens` implements TokenProvider; `backendRefreshHandler` implements
TokenRefreshHandler. The complete runnable offline composition is in
`example/authentication.dart`; its memory storage is demonstration-only.

Tokens are opaque strings. Optional access/refresh expiry dates are compared with
an injectable clock; JWTs are never decoded. An expired access token refreshes
before dispatch when permitted. An expired refresh token is never used.

## Consumer-owned secure storage

The package supplies no persistent storage. Adapt the application's secure vault;
read/write/delete must be atomic and serialized by the vault when shared outside
one AuthSession. This complete adapter delegates storage without choosing a format:

```dart
class VaultTokenProvider implements TokenProvider {
  VaultTokenProvider({required this.read, required this.write, required this.remove});
  final Future<TokenPair?> Function() read;
  final Future<void> Function(TokenPair) write;
  final Future<void> Function() remove;
  @override
  Future<TokenPair?> readTokens() => read();
  @override
  Future<void> saveTokens(TokenPair tokens) => write(tokens);
  @override
  Future<void> clearTokens() => remove();
}
```

Use platform-appropriate secure storage in the consuming app. Do not persist
credentials in plain preferences or logs. Storage errors become TokenStorageException
with a safe message and an explicitly accessible raw cause.

## Backend-defined refresh

The application owns endpoints, methods, request fields, parsing and token rotation.
No backend envelope is imposed. Use a separate unauthenticated ApiClient for refresh:

```dart
class BackendRefresh implements TokenRefreshHandler {
  BackendRefresh({required this.client, required this.endpoint,
    required this.buildBody, required this.parse});
  final ApiClient client; // Separate client without AuthenticationConfig.
  final String endpoint;
  final Object? Function(TokenPair) buildBody;
  final TokenPair Function(Object?) parse;
  @override
  Future<TokenPair> refresh(TokenPair currentTokens) async {
    final response = await client.post<Object?>(endpoint,
      config: RequestConfig(body: buildBody(currentTokens)));
    return parse(response.data);
  }
}
```

For a handler using the same client, explicitly use `AuthMode.none` on its refresh
request and avoid default credential headers. Recursive coordinator calls from
within a refresh handler's asynchronous scope fail with TokenRefreshException,
including cycles across coordinators, rather than waiting on their own flight.
Handlers must return valid tokens and impose an appropriate network
timeout; the package cannot abort arbitrary user-supplied work.

## Request policies and exclusions

```dart
final public = await client.get<Object?>('/public', config: RequestConfig(
  metadata: {authRequestSettingsKey: const AuthRequestSettings(mode: AuthMode.none)},
));
final private = await client.get<Object?>('/private', config: RequestConfig(
  metadata: {authRequestSettingsKey: const AuthRequestSettings(mode: AuthMode.required)},
));
```

The stable key is `netora.auth.settings`; its value is AuthRequestSettings.
The default mode is optional: inject available tokens, otherwise proceed. Required
mode rejects missing usable credentials. None mode bypasses loading and refresh;
it preserves explicit headers subject to destination/redirect protection.
`allowRefresh: false` disables refresh for that request. Explicit Authorization is
preserved by default and is never refreshed as though it belonged to the provider.
`overwriteAuthorization: true` explicitly selects the provider's credentials.

Extend AuthRequestPolicy for exact URI/path/method endpoint exclusions, credential
destination checks or replay decisions. AuthRequestContext is independent of Dio.
Do not use substring matching for security decisions.

## Single-flight refresh and session lifecycle

One AuthenticationConfig owns one RefreshCoordinator. Simultaneous rejected 401s
share one refresh and one token save. A delayed 401 using older tokens replays with
the current tokens instead of starting another refresh. Replayed requests cannot
refresh again. Share the same configuration across transports for the same session;
use distinct configurations/sessions for independent accounts.

```dart
await session.replaceTokens(tokensFromLogin);
await session.logout();
```

All runtime token mutations must go through AuthSession. Direct provider writes,
independent coordinators for the same storage, or cross-isolate changes cannot
participate in generation fencing. Login/logout invalidates old work immediately;
late refresh results cannot restore a logged-out session or overwrite a new login.
Queued constructor-integrated requests capture the session before Dio's asynchronous
interceptor pipeline. Failed logout persistence leaves that session invalidated in
memory; the application must resolve secure-storage failure before restarting it.

```dart
class ApplicationSessionHandler implements SessionHandler {
  ApplicationSessionHandler(this.notify);
  final Future<void> Function(SessionEndReason) notify;
  @override
  Future<void> onSessionEnded(SessionEndReason reason) => notify(reason);
}
```

Pass a handler to AuthSession. The application controls navigation/state changes.
Expiration notifications occur once per invalidated generation; callbacks run
outside the storage queue and can safely read the session. Callback failures become
SessionNotificationException. User logout has its own reason.

DefaultAuthFailurePolicy expires on explicit RefreshRejectedException or refresh
HTTP 401/403; timeouts, 503, cancellation and unknown errors preserve tokens.
Missing/expired refresh tokens preserve the session by default; configure
`expireWithoutRefreshToken: true` to terminate it. Extend AuthFailurePolicy for
backend-specific invalid-credential classification. Accepted HTTP statuses do not
enter Dio's error interceptor: accepting 401 disables automatic 401 refresh.

## Replay and cancellation guarantees

By default only GET/HEAD with reusable bodies are replayed. POST, PUT, PATCH and
DELETE require explicit `AuthRequestSettings(allowReplay: true)` or a custom policy
after the backend guarantees replay safety (for example an idempotency key).
Streams, FormData, MultipartFile, and unsupported custom bodies are never replayed,
even with opt-in. No payload is reconstructed or guessed.

Replay preserves URL, method, body, query, headers, metadata, response/content types,
timeouts, progress callbacks and cancellation. Only Authorization is replaced.
Each request has at most one replay. A repeated 401 is returned as UnauthorizedException;
it does not automatically prove the entire session should be cleared.

RequestCancellation also works during storage loading, shared refresh and replay.
Cancelling a waiter never cancels shared refresh needed by other requests. Refresh
completion/failure is still observed when every waiter cancels. Logout fences
results but does not cancel the consumer's refresh transport.

Generation changes cancel obsolete authenticated requests, including requests
paused after authentication but before transport dispatch. This cannot retract
bytes already sent or abort arbitrary consumer callbacks/storage operations.
Requests waiting for coordinated expiration receive the refresh failure after
storage clearing and session notification finish. Generation observers are detached
after request success, failure or cancellation. Storage operations reserve their
queue order before lifecycle observers run, including reentrant login/logout.

Reusable JSON-like bodies and byte lists are snapshotted when authentication
prepares a request; original dispatch and replay use that snapshot. Later caller
mutations cannot change the replay payload. Mutations before preparation can still
affect the initial payload. Streams/multipart remain excluded. Other interceptors
can alter RequestOptions, so install authentication after payload transformations.

## Authentication security and lifecycle

Trusted destinations default to the Dio base URL's exact scheme/host/port at
installation; later BaseOptions changes do not expand trust. Configure
additional exact origins via `trustedOrigins`. HTTPS is required unless deliberately
opting into `allowInsecureHttp` for a controlled environment. URL credentials are
rejected. Untrusted optional requests receive no provider token; explicit credentials
or required authentication to untrusted destinations are rejected.

Credential-bearing requests force `followRedirects: false`; validate new destinations
before sending another request. Adapters must honor that flag. Default browser XHR
cannot control redirects, so authenticated requests fail closed on web by default.
Only set `redirectControlSupported: true` for a verified adapter that enforces the
restriction. TLS validation is never disabled.

Install authentication last after destination/header-changing interceptors. Later
interceptors/adapters remain trusted application code and must not alter destinations
or forward credentials. Authentication is transport-wide: clients borrowing the
same Dio inherit its installed session. DioApiClient borrowers capture request-start
generation and retain that interceptor until every borrower closes and its active
requests finish. Closing one borrower cannot remove another's authentication.
Borrowers constructed before authentication installation inherit it when starting
their next request and acquire the same lease. Adding, removing or replacing the
authentication registration during a logical request causes SessionChangedException
at the next execution/completion check; it cannot silently change a retry's identity.
Different accounts require separate transports; duplicate installation remains
rejected. Constructor-installed interceptors are removed after the final lease;
manually installed interceptors remain caller-owned. Raw Dio calls are not tracked
as client leases and must be coordinated by their owner. Borrowed Dio is never
closed by a client. Callers own transport shutdown and separate refresh clients.

For manual AuthInterceptor installation, direct Dio calls can use
`interceptor.prepareMetadata(metadata)` as Options.extra to capture generation before
queueing. Without this, their session starts when onRequest runs. Reserve
`netora.auth.session` for the private generation stamp; it contains no tokens.

Token models, auth exceptions and diagnostics omit credential values. The package
emits no credential logs. Raw provider/transport causes and response objects may
contain secrets: use `toDiagnostics()` for logs. Secure storage, token parsing,
refresh timeout, and login endpoints remain consumer responsibilities. No proactive
background timer, JWT parsing, cross-isolate coordination or UI is added.

Raw request/response metadata, callback-generated errors and original causes are
not safe diagnostic surfaces. Custom callbacks may themselves emit secrets; the
package cannot sanitize arbitrary consumer code. The coordinator clears each active
refresh future on completion and keeps one bounded terminal-failure future for the
most recently ended generation, so delayed old 401s receive a consistent failure.
That cache may retain its raw cause until replaced or the configuration is released;
this is not a credential-zeroization guarantee.

## Optional reliability and observability

The following complete consumer example uses only the public package API. Its URL
is illustrative; use `dart run example/reliability.dart` for a fully offline demo
with fake transport, transient failure, deterministic scheduling and recovery.

```dart
import 'dart:convert';
import 'package:netora/netora.dart';

Future<void> main() async {
  final client = DioApiClient(
    config: NetworkConfig(baseUrl: 'https://api.example.com'),
    retry: RetryConfig(enabled: true, maxRetries: 3),
    observability: ObservabilityConfig(
      enableLogging: true,
      enableMetrics: true,
      correlation: CorrelationConfig(),
      logger: (event) => print(jsonEncode(event.toDiagnostics())),
      metricsObserver: (metric) {
        if (metric.kind == NetworkMetricKind.requestCompleted) {
          print('Attempts: ${metric.attemptCount}; retries: ${metric.retryCount}');
        }
      },
    ),
  );
  try {
    final response = await client.get<Map<String, Object?>>('/items');
    print('HTTP ${response.statusCode}');
  } on NetworkException catch (error) {
    print(jsonEncode(error.toDiagnostics()));
  } finally {
    client.close();
  }
}
```

Printing belongs to the consuming example, never to production library code.
All three observability capabilities can be enabled separately; supplying a sink
without its enable flag produces no events. No analytics or logging dependency
is required, and nothing is persisted automatically.

## Retry configuration and eligibility

`RetryConfig` is immutable, takes snapshots of status/failure sets, and validates
counts, durations, finite multipliers and portable duration limits immediately.
Defaults: disabled, two additional retries, 200 ms initial delay, 30 s maximum,
multiplier 2 and full jitter. `maxRetries` excludes the original attempt and auth
replay. A maxRetries of 3 permits at most four general executions, with at most
one additional auth replay across the logical request.

Default methods are GET and HEAD. Default statuses are 408, 429, 502, 503 and 504;
500 requires explicit selection. Connection failures and connection/send/receive
timeouts are eligible only for requests safe to repeat. Transformation timeout
is separately configurable through `retryableFailures`. Cancellation, TLS errors,
programming failures, authentication failures, and 400/401/403/404/422 never become
general retries, even under a permissive custom policy.

Use stable metadata key `netora.retry.settings` via the exported constant:

```dart
final created = await client.post<Object?>('/items', config: RequestConfig(
  body: {'name': 'Example'},
  headers: {'Idempotency-Key': 'consumer-generated-key'},
  metadata: {
    retryRequestSettingsKey: RetryRequestSettings(
      config: RetryConfig(enabled: true, maxRetries: 1),
      allowReplay: true,
    ),
  },
));
```

Only opt into POST/PATCH/PUT/DELETE replay when the backend guarantees its safety.
A custom RetryPolicy receives method, failure kind, status, retry count and replay
permission; it can allow a method but cannot bypass mandatory exclusions. An
explicit `allowReplay: false` in either RetryRequestSettings or AuthRequestSettings
always denies general replay. Request settings can enable/disable or fully replace
the client's RetryConfig without mutating it.
For authenticated non-idempotent requests, permission for general retry and auth
replay is independent: opt into both explicitly when the backend guarantees safety.

Streams, multipart, unsupported objects and cyclic bodies are never automatically
retried. Reusable JSON-like/byte bodies, and supported header/query collections,
are snapshotted for reliable requests before first dispatch. Caller mutations do
not change retry content. Arbitrary metadata objects remain shallow references.
Decoding happens once after final response; decoder exceptions are never retried.
RequestConfig's optional `onSendProgress`/`onReceiveProgress` callbacks preserve
transport-independent signatures through attempts.

## Backoff, jitter and rate limits

For zero-based additional retry index i:

`capped = min(maxDelay, initialDelay * multiplier^i)`

Full jitter chooses a uniform delay from zero to capped, rounded down to integer
microseconds. `RetryJitter.none` uses capped directly. The injected `random` function
must return a finite value in [0, 1]; deterministic sources are useful in tests.
Zero initial delay stays zero. Exponential computation caps before overflow even
for large retry indexes. Production scheduling rounds fractional milliseconds up
and uses cancellation-aware one-day timer chunks to avoid browser timer overflow.

`RetryAfterParser` supports nonnegative delta-seconds and all three HTTP-date
forms, including the RFC 850 two-digit-year rule. These formats are defined by
[RFC 9110](https://www.rfc-editor.org/rfc/rfc9110.html#section-10.2.3).
Header lookup is case-insensitive; dates use injected UTC time (`utcNow`). Invalid
headers fall back to backoff, and past dates imply zero additional server wait.
Retry-After combines as `max(backoff, server minimum)`; jitter never shortens the
server minimum. An excessive server wait stops retry rather than being capped
and causing an early request. No 429 retry is indefinite.

`maxTotalRetryDuration` is a monotonic dispatch budget from logical invocation,
including initial attempt/auth time and waits. A retry is not scheduled if its
wait exceeds the remaining budget, and the deadline is checked again before
dispatch. Already-running attempts are governed by transport timeouts; this option
is not a hard deadline that aborts an active request. Configure initial/max delay,
count and total budget together to bound application recovery time.

## Scheduling, cancellation and authentication interaction

General retry runs around ApiClient logical execution, outside Dio's auth chain.
401 stays exclusively owned by AuthInterceptor; general retry never initiates
refresh. One private auth stamp is kept through all attempts, including one auth
replay budget. Retry counters are separate. Fresh attempts read current provider
tokens without retaining an injected old Authorization header. Login/logout fences
pending retries and cancels their backoff; same-session token rotation is used by
later attempts.
Requests excluded through AuthMode.none or a public-endpoint policy remain
independent of that session's login/logout, including their retry waits.

Consumer refresh handlers run in a guarded asynchronous scope. Ordinary requests
made from that handler, even through a generally retry-enabled client, do not use
general retry unless their own RetryRequestSettings supplies an explicit enabled
config. This includes separate refresh clients. Such opt-in belongs to the handler:

```dart
final refreshed = await refreshClient.post<Object?>(refreshEndpoint,
  config: RequestConfig(body: refreshBody, metadata: {
    authRequestSettingsKey: const AuthRequestSettings(mode: AuthMode.none),
    retryRequestSettingsKey: RetryRequestSettings(
      config: RetryConfig(enabled: true, maxRetries: 1), allowReplay: true,
    ),
  }),
);
```

The consumer must guarantee refresh replay safety and keep refresh unauthenticated.
The coordinator rejects recursive refresh in the handler's asynchronous scope;
arbitrary consumer waits or work outside that scope cannot be bounded by this guard.
Separate handler transports remain recommended.

RequestCancellation works during backoff, at retry dispatch, and during active
attempts. TimerRetryScheduler removes its timer and listener on completion or
cancellation. Implement RetryScheduler for fake time or specialized application
scheduling; it must observe cancellation and release resources. Cancelling one
logical request never cancels another request's wait or shared auth refresh.
Retry exhaustion returns the final classified NetworkException with original
cause/trace; cancellation and auth invalidation retain their own classification.

## Safe structured events and correlation

Log kinds cover request started, response received, request failed, retry scheduled,
retry attempted, retry exhausted, cancelled and completed. NetworkLogEvent contains
only generated internal identity, known method, counters, status, durations and
enumerated failure category. No URL, path, query, header, payload, metadata value
or raw error is passed to a logger. Metrics use the same allowlisted approach.
Observer failures, synchronous or asynchronous, are caught and not awaited; the
network result is preserved. Consumer side effects cannot be sandboxed by the library.

CorrelationConfig optionally emits an X-Request-ID (or configured safe header).
Default generation uses 128 cryptographically random bits from Dart Random.secure.
One ID survives auth replay/general retry. At a trusted origin, an existing valid
caller value is preserved unless overwriteExisting is enabled. A custom generator
is supported; throwing/invalid generators result in header omission, not failure.

Caller/custom correlation values are never included in safe logs or metrics,
because they could contain credentials. Events use a separate internally generated
requestId; for default-generated headers it is the same ID. Correlation is restricted
to exact HTTPS origins captured at installation; unknown destinations lose even
caller-provided correlation headers. Configure additional trustedOrigins explicitly.
An attempt guard rechecks the actual destination after preconfigured interceptors,
including URI rewrites, and strips the header if it is no longer trusted. Configure
destination/header-changing interceptors before constructing DioApiClient; guards
cannot protect against consumer code appended after them or a forwarding adapter.
Credential/transport header names and CRLF/oversized IDs are rejected or omitted.
When emitting correlation, redirects are disabled. Unsupported browser redirect
control suppresses the header; only opt in for a verified enforcing adapter.

## Timings, metrics and shared transport ownership

`MonotonicClock`/`StopwatchClock` measure elapsed durations without wall-clock jumps.
Inject a fake clock along with a fake scheduler for deterministic tests.
When a timing sample used only for reporting fails or moves backwards, the
reported duration is zero. Admission and retry budget checks still use the
clock directly. A failed initial read releases request registrations.
NetworkMetrics emits attemptCompleted and requestCompleted records. Counters are
cumulative per logical request; aggregate final counts from requestCompleted only.

An attempt means a Dio pipeline execution, including auth replay. It can fail
during token loading before socket dispatch. Attempt duration includes auth work
within that pipeline; total duration includes all attempts, coordination and waits.
`retryCount` counts general retries actually dispatched, not merely scheduled waits
or auth replay. `retryWaitingDuration` measures actual elapsed wait, including partial
cancelled waits. Each final record reports one logical request and success/failure/
cancellation, along with final status where available.

Retry config and observability context belong to each DioApiClient/logical request.
A shared, configuration-free attempt tracker reads only that private context and
is registered once per transport with leases. Closing one client does not remove
another's tracker or alter its callbacks/retry settings. Constructor rejection does
not retain a tracker lease. Auth remains transport-wide; do not mix accounts on
one Dio.

Owned client shutdown cancels its logical requests/backoff before closing Dio.
Borrowed client shutdown preserves the existing graceful policy: active bounded
requests complete and then release leases; caller-owned Dio stays open. Direct
raw Dio calls do not gain general retry, correlation or logical callbacks from
the ApiClient runner. Raw caller requests/metadata are not safe logging payloads.

## Phase 3 limits

No caching, circuit breaker, connectivity monitor, distributed quota enforcement,
background scheduler, persistence, persistent transfer queue or analytics SDK is implemented.
There is no globally enforced QPS limit: 429 handling applies to each request.
Accepted error statuses bypass retry/auth error handling. Custom adapters,
destination-changing interceptors, secure storage, callback side effects, and
multi-isolate session changes remain consumer integration boundaries. Timer
granularity can overshoot waits; the scheduler does not deliberately shorten them.
The monotonic budget bounds dispatch, not an active socket's complete lifetime.

## Optional file transfer layer

`FileTransferClient` has upload, download and close methods. `DioFileTransferClient`
composes the existing DioApiClient lifecycle, auth coordinator, retry runner,
correlation, error mapping and final network observations. Configure it with
either NetworkConfig or an externally owned Dio, just like DioApiClient:

```dart
final transfers = DioFileTransferClient(
  config: NetworkConfig(baseUrl: 'https://api.example.com'),
  authentication: authentication, // Optional existing AuthenticationConfig.
  retry: RetryConfig(enabled: true), // Optional; uploads still require opt-in.
);
```

Alternatively, `DioFileTransferClient.usingClient(existingDioApiClient)` borrows an
existing logical client. Closing that transfer facade does not close the borrowed
client. All new public types use `package:netora/netora.dart`.
The complete offline example is `example/file_transfer.dart`; it demonstrates
multipart upload, typed response, memory download, progress, resume and cancellation.

## Multipart, multiple files and raw uploads

```dart
final uploaded = await transfers.upload<int>(UploadRequest(
  path: '/files',
  files: [
    UploadFile(fieldName: 'document', filename: 'report.pdf',
      contentType: 'application/pdf',
      source: TransferSource.fromPath('/documents/report.pdf')),
    UploadFile(fieldName: 'attachment', filename: 'note.txt',
      source: TransferSource.fromBytes([65, 66, 67])),
  ],
  fields: {'category': 'reports'},
  config: RequestConfig<int>(
    headers: {'X-Custom': 'example'}, queryParameters: {'version': 1},
    decoder: (data) => (data as Map<String, Object?>)['id'] as int,
  ),
  onProgress: (progress) {
    if (progress.percentage != null) print(progress.percentage);
  },
));
print(uploaded.response.data);
```

Multipart supports repeated field names, additional string form fields, explicit
filenames/MIME types and multiple files. Filenames are metadata, never filesystem
destinations. CRLF/control characters, path separators, drive prefixes and traversal
filenames are rejected. Multipart parts require known lengths; unknown lengths fail
before dispatch instead of silently buffering the stream. FormData/MultipartFile
objects are created fresh for every permitted attempt, never reused after finalize.

For an endpoint accepting a single streamed body, set `multipart: false`, pass
one file and no fields. The optional method is POST, PUT or PATCH. Raw streams can
have unknown length; the server/adapter must support that request framing.
Known source lengths are checked against actual content, including empty files.

Transfer request config supplies headers, query, auth/retry metadata, cancellation,
timeouts, upload response representation/decoder and optional core progress callbacks.
The transfer layer manages the body, content type and redirects. Downloads also
manage response streaming and status acceptance; config body/decoder/status overrides
do not replace download validation.

## Source contracts and replay safety

- `TransferSource.fromBytes`: takes an immutable byte snapshot; replayable.
- `TransferSource.fromStream`: one-shot consumer stream with optional length.
- `TransferSource.fromReader`: a content-reader factory; optional length and explicit
  replayable declaration. Each permitted reopen must return fresh, identical bytes.
- `TransferSource.fromPath`: native file streaming and asynchronous length lookup.
  Replayable is false by default; opt in only for content guaranteed immutable for
  the logical transfer. The package does not snapshot a large file into memory.

Native file reads close their subscriptions/handles on completion or cancellation.
Consumer streams/controllers/readers are not closed as application resources;
only the operation's subscription is cancelled. Custom readers must honor that
subscription cancellation and release resources they own.

Upload general retry and 401 replay are disabled by default, even if the client
has retry enabled. Explicit `UploadRequest(allowReplay: true)` requires every source
to be reconstructible; false auth/retry replay metadata still denies replay. It
permits safe auth replay and, if the effective RetryConfig is enabled, general retry:

```dart
await transfers.upload<Object?>(UploadRequest(
  path: '/files', allowReplay: true,
  files: [UploadFile(fieldName: 'file', source: TransferSource.fromBytes([1, 2]))],
  config: RequestConfig(headers: {'Idempotency-Key': 'stable-consumer-key'}),
));
```

Idempotency keys prevent duplicate side effects only when the backend implements
those semantics. Reconstructible bytes alone do not prove business-level safety.
One logical auth replay budget spans general retries; session generation changes
cannot reopen content under another account. Preflight refresh before transmission
remains possible for an expired token. A partially transmitted one-shot upload is
never silently repeated after 401, timeout or disconnection.

## Streaming download and destinations

```dart
final result = await transfers.download(DownloadRequest(
  path: '/files/123/download',
  destination: TransferDestination.fromPath('/downloads/report.pdf'),
  expectedSize: 4096,
  config: RequestConfig(receiveTimeout: Duration(seconds: 60)),
));
print(result.totalSize);
```

Destinations are chosen explicitly by the consumer; Content-Disposition filenames
are never interpreted as paths. Caller paths are trusted application configuration,
not a filesystem sandbox. Native parent directories must already exist.

Native destinations write into private temporary directories beside the target.
Existing targets are rejected unless `overwrite: true`. An overwrite session
records the original file's identity and contents. It checks them before and
after moving the original to private storage. The target can briefly be absent.
Publication and backup restoration both require a vacant name. A writer that
claims the name between the check and the operation keeps it.

On Windows, publication uses a same-volume move without replacement. Rollback
can retire the published file only after an exclusive handle matches the pinned
volume and file ID, last write time and SHA-256 digest. The same handle performs
removal. Failure to establish ownership leaves the occupant in place. These
checks add full file reads and can reject files held open by other applications.
POSIX destinations require hard links. Linux rollback checks the published
inode and its contents, moves a matching candidate to private storage, and
checks again before retirement. If another writer replaced the candidate
during the move, Netora tries to return it without replacing any newer file.
If the name has already been claimed, inspect the private `withdrawn` file.
On both Windows and Linux, cancellation restores the original when ownership
can be established and the name is available. Uncertain ownership results in
a recovery conflict. No shared path is unconditionally unlinked.

On POSIX, successful overwrite can leave a private
`.network-transfer-*/retained` file. This last link protects late writes
through descriptors opened before publication. Linux removes it only with
a read lease and a matching digest. If verification fails or the platform
lacks supported leases, keep the recovery file until writers have closed,
then reconcile it with the target. On such platforms allow space for retained
originals and expect conservative rollback when the target is occupied.
Conflicts without a backup release empty staging directories. Unexpected
files are never removed recursively during rollback.

When recovery cannot restore an original, look for the retained copy in the
private `.network-transfer-*` directory. Its usual name is `backup`. A second
failure during restoration can leave it under `restoring`.
The destination `TransferException.cause` holds a `TransferCleanupException`
with the initiating failure and the rollback error. For a conflicting target
with a saved original, the rollback `FileSystemException.path` identifies the
recovery file. If no original existed there is no backup. Inspect raw
exceptions only in trusted recovery code. Verify the
original and resolve any conflicting target before restoring it. Never select
an arbitrary backup by directory order.

After publication, a cleanup error leaves the new file in place and raises
`TransferCleanupException` with no primary failure. Check the target before
retrying. The native implementation cannot guarantee recovery across a crash.
Normalized target/partial paths have in-isolate collision leases. Use a trusted
parent and private staging directory. Reserve the partial path for this transfer.
These guards do not coordinate writes through aliases, memory mappings, hostile
directories or remote storage. Use a custom destination for stronger guarantees.

`PartialDownloadPolicy.delete` removes new failed staging data. For interrupted
downloads, `preserve` saves progress at the configured partialPath (default
target + `.part`) after closing handles.
Existing resume prefixes stay unchanged until successful commit or explicit
preservation of a newly accepted longer prefix. Native resume stages a copy of the
prefix, trading additional disk space for corruption protection; it does not buffer
that prefix in Dart memory. A successful resumed commit removes its consumed
partial path. A fresh download leaves an unrelated existing partial untouched.
Fresh downloads using `preserve` require `overwrite: true` to replace an existing
partial, including an explicit Range restart; a partial created before preservation
is also checked. Failed preservation
still attempts private staging cleanup and releases the path lease.

Other destinations:

```dart
final memory = MemoryTransferDestination(maxBytes: 1024 * 1024);
await transfers.download(DownloadRequest(path: '/small', destination: memory));
final bytes = memory.bytes; // Immutable completed snapshot, or null before commit.

final writer = TransferDestination.fromWriter(
  (chunk) async => await consumerWrite(chunk),
  flush: () async => await consumerFlush(),
);
await transfers.download(DownloadRequest(path: '/large', destination: writer));
```

Memory destinations are intentionally bounded (8 MiB default), for small files;
their byte/partial snapshots are not a large-file strategy. fromWriter awaits each
write and optional flush, allowing backpressure and write failure reporting.
fromSink accepts a caller-owned StreamSink and never closes it. Its completion
means bytes were accepted by add, not that a still-open sink durably persisted them;
use fromWriter with a confirming flush for stronger acknowledgement. Consumer
writers/sinks cannot be rolled back by the package and do not support built-in resume.

Custom TransferDestination/TransferWriteSession implementations can provide their
own resume, staging, readable integrity view and atomic commit. commit must check
the supplied checkActive callback after its asynchronous preparation and immediately
before publication; failed commits must roll back, and abort must release owned
resources. Consumer resources remain consumer-owned.

## Progress, cancellation and transfer events

TransferProgress reports direction, status, attempt, transferred bytes, optional
total and percentage. Unknown totals produce null percentage. Empty transfers
produce 0 before completion and 100 only when completed; no division by zero.
Upload progress counts file content read/admitted to transmission, excluding
multipart framing; it does not prove remote persistence or exact socket delivery.
Download progress counts writes accepted by the destination, including a resumed
prefix; it does not mean every chunk has already been fsynced. Completed status is
emitted only after integrity checks, finalization and core request completion.
Progress resets per reconstructed upload attempt; metrics retain cumulative attempts.

RequestCancellation works during preparation, reading, multipart transmission,
auth refresh, headers, streaming, writing and commit. Logout/login cancels bound
transfers; AuthMode.none/public exclusions remain independent. Cancelled work never
returns success. Cancellation cannot retract sent bytes or a publication already
committed. Arbitrary consumer write/validator/commit futures must finish so cleanup
can safely run; they cannot be forcibly aborted. Configure those operations' own
timeouts. Receive timeout can include periods of paused input/slow storage.

Download responses use a temporary configuration-free adapter lease that gates
input until the pull reader is ready. It prevents eager Dio response buffering
during destination preparation and restores the original adapter after the final
active download. Scoped response tokens release discarded bodies/timers without
turning successful completion or failed negotiation into logical cancellation.
Adapters that internally buffer full payloads remain outside this guarantee.

Existing ObservabilityConfig still emits safe logical/attempt events and correlation
IDs. Logical completion/duration now covers streamed writing and finalization;
attempt duration still describes the Dio pipeline through headers, not socket sends.
`TransferObservabilityConfig` optionally adds immutable TransferEvent logging and
terminal metrics with internal transferId, direction, bytes, attempts, duration,
status and resumed flag. It is disabled by default; callbacks receive no file
paths, filenames, URL, body, metadata or exception. Callback failures are isolated.

Transfer event attempts count body/request constructions; bytesAttempted counts
content read/accepted across attempts. committedBytes is zero for failed/cancelled
logical transfers and the full successful size (including a resumed prefix) on
completion. Upload commitment means successful logical acknowledgement, not durable
backend storage. The transferId is independent of the stable network correlation
ID; neither contains caller-provided secrets. Raw response headers remain raw data.

## Optional download resume and integrity

```dart
await transfers.download(DownloadRequest(
  path: '/files/123/download',
  destination: TransferDestination.fromPath('/downloads/report.pdf'),
  resume: DownloadResume(offset: 2048, etag: '"resource-v1"', expectedTotal: 4096),
  expectedSize: 4096,
  partialPolicy: PartialDownloadPolicy.preserve,
));
```

Persist resume identity/offset metadata alongside the trusted partial in consumer
storage; the library does not infer resource identity from a pathname. Memory
destinations can be seeded with initialPartial. Range and If-Range are managed by
DownloadResume; direct request-config Range headers are rejected.

Strong ETag is preferred; weak ETags are rejected. Last-Modified must be a valid HTTP
date and requires `lastModifiedIsStrong: true` when it is the only trusted validator.
That declaration is the consumer's assertion about the original representation;
date equality alone cannot prove strength. Default resume requires a validator.
`allowUnvalidated: true` is an explicit consumer assertion that identity is otherwise
known; it weakens protection and is not recommended for changing resources.
These validator rules follow [RFC 9110 If-Range](https://www.rfc-editor.org/rfc/rfc9110.html#section-13.1.5).

206 requires matching start offset, consistent Content-Range/end/total, body length
and returned validators. A `*` total requires an independently known expected total
or expectedSize; unknown complete size alone cannot establish full-file completion.
Wrong/missing ranges or changed validators fail before altering the partial.
200 after Range fails by default; `RangeIgnoredPolicy.restart` explicitly permits
a fresh staged full download, never appending it to the old prefix. 416 commits an
already complete prefix only with matching `bytes */N`, identity and size; its error
representation is discarded. Other 416 cases fail. See [RFC 9110 Content-Range](https://www.rfc-editor.org/rfc/rfc9110.html#section-14.4).
Encoded responses are rejected for this identity-byte transfer path.

Downloads can retry eligible GET failures before content writing through the existing
runner. Once streaming/writing starts, errors are terminal; the package does not
repeat writes or silently reconnect. Start a new validated resume request for
interrupted downloads. General retry count, Retry-After, dispatch budget, auth
single-flight/replay budget and generation fencing retain Phase 3 semantics.

`expectedSize` validates the final whole size. Optional validateIntegrity receives
length and an openRead factory over staged complete content. It can incrementally
verify a consumer-chosen checksum without a library hashing dependency:

```dart
final request = DownloadRequest(path: '/file',
  destination: TransferDestination.fromPath('/downloads/file'),
  validateIntegrity: (content) async {
    return await verifyChecksum(content.openRead()); // Consumer-owned algorithm.
  },
);
```

Return false to reject; validator programming errors propagate. Readable integrity
views are supported by native/memory sessions; writer/sink sessions cannot expose
content for hashing. Native and memory destinations discard the new staging
data after a size mismatch or a validator that rejects or throws, even with
`preserve`. The previous partial remains unchanged. Keep using the validator
on retries, including 416 completion. Custom destinations own their abort and
partial retention behavior.

## Transfer errors, platform support and ownership

HTTP, connection, timeout, auth and cancellation failures retain existing classes.
TransferException classifies source, destination, unsupported source, resume or
integrity failures and preserves raw cause/trace. Native permissions, missing files
and storage exhaustion retain their FileSystemException/OS cause. Safe strings and
diagnostics omit sensitive paths/content. TransferCleanupException exposes both
primaryFailure and cleanupFailures when cleanup also fails; neither is serialized
into safe diagnostics. Programming errors remain programming errors.

The portable layer has no unconditional dart:io import. Native path access is behind
conditional adapters; unsupported path access fails explicitly. Bytes, readers,
custom writers and memory contracts compile to JavaScript. Compilation is not a
browser-runtime or browser-memory-efficiency guarantee: browser adapters can buffer,
XHR redirect limitations remain, and authenticated browser transfers need a verified
enforcing adapter. No Flutter/plugin dependency or backend envelope is required.
The Phase 4 audit also ran seven deterministic tests in headless Chrome using a
controlled adapter: multipart, resume/integrity, cancellation, flush failure,
corrupted prefixes, native-path stubs and browser authentication defaults. This
verifies the portable pipeline at runtime; real XHR/CORS and browser buffering
remain unverified. See [PHASE4_AUDIT.md](PHASE4_AUDIT.md).

Owned core transport disposal cancels logical work. Injected Dio remains owned by
the caller: active transfers finish under the existing graceful borrowed policy,
then release auth/observer/adapter leases. usingClient preserves the supplied core
client. Close is idempotent and blocks new transfer work. Shared Dio has one auth
session; different accounts require separate transports. Later consumer middleware,
direct provider writes, cross-isolate mutations, filesystem races and backend
idempotency remain the documented integration boundaries. No persistent transfer
queue, automatic resume metadata store, multipart range download or resumable-upload
protocol is implemented.

## HTTP caching and offline reads (Phase 5)

Caching is an optional private application cache, disabled by default. It runs
inside DioApiClient's logical request lifetime, before consumer decoding and after
the existing retry/auth pipeline. Uploads, streamed downloads and resume always
bypass it. Ordinary API signatures and transport ownership remain unchanged.

```dart
final api = DioApiClient(
  config: NetworkConfig(baseUrl: 'https://api.example.com'),
  cache: CacheConfig(
    enabled: true,
    policy: CachePolicy.cacheFirst,
    defaultTtl: const Duration(minutes: 5),
    maxEntries: 100,
    maxBytes: 8 * 1024 * 1024,
    maxEntryBytes: 1024 * 1024,
  ),
);
final first = await api.get<Map<String, dynamic>>('/catalog');
final next = await api.get<Map<String, dynamic>>('/catalog');
print(next.cache?.source); // network, cache, revalidated, or offline.
print(next.cache?.isStale); // Explicit for cached/offline delivery.
```

Use per-request metadata without changing RequestConfig's existing contract:

```dart
final response = await api.get<Map<String, dynamic>>('/catalog',
  config: RequestConfig(metadata: {
    cacheRequestSettingsKey: CacheRequestSettings(
      policy: CachePolicy.networkFirst,
      offlineFallback: true,
      allowStale: true,
      ttl: const Duration(minutes: 1),
    ),
  }),
);
```

| Policy | Behavior |
|---|---|
| networkOnly | Network only, without cache reads or writes. |
| noStore | Application opt-out: no reads or writes; independent of server directives. |
| cacheOnly | No dispatch; return usable data or CacheMissException. Disabled/ineligible caches also miss. |
| cacheFirst | Serve fresh data; otherwise request/validate it. |
| networkFirst | Always request/validate; fallback requires explicit permission and an eligible failure. |
| refresh | Always request, conditionally when a matching validator exists, then update safely. |

cacheOnly can accept bounded stale data when explicitly requested. Other policies
use stale data only through explicit offline fallback. CacheConfig.maxStale caps
that permission (one hour by default). A numeric request max-stale can only shorten
that window; request TTL is a hard age limit even with stale permission.
no-cache requires validation even while
max-age is positive. must-revalidate prohibits stale reuse. Preferences cannot
override these server restrictions. TTL overrides can shorten server freshness;
they cannot extend it. Cached data describes a previously authorized response,
not a new server-side authorization check.
The cache tracks its latest observed wall time per client runtime. When the clock
falls behind that point, cache reads/fallback and new admission are disabled until
it catches up; ordinary network results remain available. This prevents observed
expiration from being reversed in that runtime. Across restarts or independently
created runtimes, the consumer must supply a trustworthy clock; stored wall times
cannot detect every unobserved clock correction.

### HTTP semantics and eligibility

This implements a documented subset of [RFC 9111](https://www.rfc-editor.org/rfc/rfc9111.html),
not a general shared proxy or complete RFC implementation. GET/HEAD with no body
and successful HTTP 200 are eligible. Explicit non-replayable flags, caller-supplied
conditionals/ranges, auth endpoint path segments, credential request headers/query
names, Set-Cookie, credential response fields/known token values, arbitrary objects,
streaming and cross-origin destinations are excluded. CacheEligibilityPolicy may
narrow admission further; it cannot permit unsafe methods or override no-store.

Supported: no-store, no-cache (qualified forms validate the whole representation),
private/public as a private cache, max-age, must-revalidate, Expires, Date, Age,
weak/strong ETag, Last-Modified and conservative Vary. Age includes apparent age,
response delay and resident time; served cache headers expose the updated Age.
Request Pragma: no-cache requires validation when Cache-Control is absent;
Cache-Control takes precedence when both are present. Response Pragma is not used
to grant freshness. Malformed or conflicting headers prevent storage. Unknown extensions also prevent
storage. Large delta-seconds saturate rather than overflow.

s-maxage/proxy-revalidate are shared-cache directives and do not control this
private cache. immutable does not extend TTL. stale-if-error/stale-while-revalidate
grant no automatic fallback or background work. There is no heuristic Last-Modified
freshness, shared-cache field filtering, 206 response caching, negative caching,
automatic mutation invalidation or offline write queue.

ETag is preferred over Last-Modified. Revalidation supplies If-None-Match or
If-Modified-Since. A matching 304 returns the stored HTTP 200 representation with
merged metadata and source `revalidated`; unexpected/mismatched 304 is a typed
CacheValidationException. Malformed 304 metadata, Vary star and changed dispatched
conditional headers fail before decoding. Cached deliveries recheck invalidation
and freshness after status callbacks, before decoding and at final completion.
A 304 carrying no-store may be delivered once after
validation while removing its stored entry. Decoders run independently per caller;
decoder errors and cancellation cannot turn into cache fallback or successful writes.

All supplied non-sensitive request headers conservatively distinguish variants,
including Accept and Accept-Language. Vary names are retained without raw request
values. Vary star, credentials, ignored control/correlation headers or malformed
names prevent caching. Query ordering/multiplicity and representation types remain
distinct. Runtime rechecks the completed request's destination/method/headers before
admitting or reusing validated content. Dynamic routing/credentials should be
represented in RequestConfig or AuthSession rather than hidden middleware state.

### Memory and persistent storage

MemoryCacheStore provides predictable LRU eviction, entry and serialized-byte
budgets, atomic in-isolate writes, deletion, clear, scope/resource invalidation and
explicit expiration pruning. Expired entries remain bounded for optional fallback
until evicted or pruned. The byte budget measures serialized entries, not exact
Dart heap/RSS overhead. Payloads use JSON, text, bytes/base64 or empty encodings;
each delivery decodes a fresh object. Metadata is deeply immutable.

Supply `CacheConfig(store: yourStore)` to implement persistence with CacheStore.
No database or Flutter storage dependency is imposed. CacheEntry.toJson/fromJson
defines version 1 and rejects incompatible/malformed entries. Persist only that
schema, not raw Dio responses, exceptions, request metadata or domain instances.
The consumer owns supplied stores, their durability, encryption and size limits.
Closing a client never closes or clears a supplied store.

Persistent write must atomically compare expectedRevision and expectedEntryId,
and evaluate isValid at publication after asynchronous preparation. Null expected
entry ID means the key must still be absent. Each successful delete, resource/scope
invalidation, clear or prune call advances the revision by exactly one, including
calls matching no entries. This unit-step contract distinguishes a validating
request's own no-store deletion from concurrent invalidation. Revisions must not
reset during a store's active lifetime. Invalidation advances the revision;
writes preserve it but replace the entry's validationId. Coordinate these checks
across every client/isolate/process using the store, and never expose partial
entries. Storage callbacks must finish; the library cannot interrupt arbitrary
consumer IO. By default storage failures are allowlisted events and successful
network responses remain usable. cacheOnly or failOnStorageError surfaces a typed
CacheStorageException. Revalidation fails closed when its delivery revision cannot
be established. Explicit invalidation errors are always reported. A store that
ignores atomicity, revision or publication guards can resurrect content; the
package cannot enforce these guarantees inside an arbitrary adapter.

Automatic eviction checks both the revision and the validationId seen at lookup.
MemoryCacheStore removes a matching entry synchronously and advances its revision.
Custom stores have no conditional delete method. Netora uses their guarded write
to replace the matching representation with an expired version-1 entry with an
empty payload and no validators. This write preserves the store revision. Netora
treats the marker as a miss, and it occupies space until replaced or pruned.
A conflicting eviction leaves the newer entry intact. A network 200 can still
be delivered, while a 304 requiring eviction fails with CacheValidationException
if the eviction cannot be confirmed.

### Authentication scopes and keys

Default scopes combine random session identity, generation and guest/authenticated
class, protected with HMAC-SHA256. They do not derive identity from tokens or from
generation alone. Logout/login makes old entries unreachable through the API.
Reads, cached validation, decoding, fallback and publication recheck the original
session. Refresh preserves the same identity scope and existing single-flight
budget. Different accounts cannot install independent auth sessions on one Dio;
use separate transports as in earlier phases.

Default namespace/key secrets are fresh at runtime. Reusing a persistent store
after restart therefore fails closed. To reuse entries deliberately, supply both
HmacCacheKeyStrategy(secret: securelyRetainedSecret) and
PersistentCacheScopeStrategy(verifiedAccountScopeResolver). The resolver must return
a tenant/account namespace established by trusted application identity, including
the unauthenticated case. The strategy appends generation and authentication class.
Do not use a shared mutable global account ID or raw tokens as the resolver.
Custom key material is re-hashed with mandatory URI/method/scope/header/type
distinctions, so it cannot accidentally collapse account or resource boundaries.

Keys contain no raw URL/query/header/scope values. This does not encrypt payloads
or make an untrusted store safe. Unknown application secrets cannot be recognized
universally: use server no-store/no-cache, narrow eligibility for sensitive endpoints,
and protect persistent storage and retained key secrets. Direct store access and
already delivered response data remain consumer-owned; scope changes do not erase
copies retained by the application. Explicitly invalidate old scopes if deletion
is required.

### Offline reads, invalidation, retry and lifecycle

Offline fallback is disabled by default. When enabled, only connection failures
and connection/send/receive timeouts are eligible after the normal retry engine
finishes. HTTP 401/403/validation failures, certificates, programming errors,
transform timeouts, cancellation, session changes and security policy errors never
fall back. A fallback miss preserves the network failure. There is no second retry
engine, background synchronization or automatic request coalescing. Concurrent
revalidation uses per-entry compare-and-swap to protect newer stored representations;
independent caller cancellation remains independent.

```dart
final info = response.cache!;
await api.cache.invalidateEntry(info.entryKey!);
await api.cache.invalidateResource(info.resourceKey!); // All variants in that scope/method.
await api.cache.invalidateScope(info.scope!);
await api.cache.pruneExpired(DateTime.now().toUtc());
await api.cache.clear(); // Explicitly clears the entire supplied store, all scopes.
```

Invalidate relevant GET and HEAD resources after a successful write. Mutations do
not trigger broad automatic invalidation. Invalidation fences in-flight writes;
it does not cancel the caller's otherwise valid network response. A cached body
validated by 304 still depends on its entry and fails on concurrent invalidation,
including during publication. A store-wide
revision conservatively also suppresses other pending writes after any invalidation,
without deleting unrelated entries. Borrowed close permits active work to finish,
blocks later writes/events and releases owned memory after active requests finish.
This also blocks automatic eviction. After close, administrative calls through
the client's cache controller fail with StateError, even through a retained
reference. Close cannot recall an explicit operation already submitted to a
store. Owners can still manage a supplied store directly or through a standalone
CacheController.

### Cache observability and browser status

CacheObservabilityConfig independently enables logger/metricsObserver. CacheEvent
contains only kind, status and duration. Hit/miss describes lookup presence;
expiration/revalidation/fallback/write/invalidation/storage-failure are separate
events. URLs, keys, scope IDs, headers, bodies and raw errors never enter these
events. Sync/async observer failures do not replace results. Existing logical
metrics still count one request, with zero Dio pipeline attempts for a cache hit.

Browser XHR cannot enforce redirect control. Caching therefore bypasses it by
default; authenticated requests retain the existing fail-closed behavior. Enable
redirectControlSupported only for an adapter verified to enforce the policy.
Portable tests use a deterministic enforcing adapter in headless Chrome. Run
`dart run tool/cache_xhr_audit.dart` for five real XHR tests against an ephemeral
loopback server: default cache bypass, conditional-header CORS preflight/304,
CORS rejection, automatic redirects despite followRedirects=false, and cancellation.
Browser-managed HTTP caching is separate from this package and may still reuse
responses while the package's cache is bypassed. Ambient cookie handling, browser
persistence, TLS and large-memory behavior remain unverified. These focused checks
do not establish unrestricted browser cache/auth production readiness.
Crypto is pure Dart and supports the portable
key pipeline without a Flutter dependency.

Run `dart run example/caching.dart` for a complete offline example covering network,
hit, expiration, conditional validation, stale fallback and invalidation.
See [PHASE5_REPORT.md](PHASE5_REPORT.md) for architecture, validation and limitations.
See [PHASE5_AUDIT.md](PHASE5_AUDIT.md) for independently reproduced defects,
corrections, storage requirements and browser integration evidence.
