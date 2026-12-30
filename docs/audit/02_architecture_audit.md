# Netora · Phase 1.2 Architecture Audit

**Revision** `e89e540b3028dec597a3d1f75596ada6778f24d6` · netora 0.5.0 · read-only source review

## 1. Decision summary

Keep the existing public contract stable while validating three boundaries first. A failed native overwrite can put the backup at risk during cleanup. An older cache operation can delete a newer entry. An injected clock can interrupt request registration before cleanup is guaranteed. These are source-derived failure scenarios. No data loss, production incident or runtime failure was reproduced during this review.

The package has an acyclic local import graph and usable seams for time, retry scheduling, storage, token handling, request execution and transfer destinations. Its transport-independent vocabulary is stronger than its implementation separation. The main integration point is the 286-line `DioApiClient._request`, which coordinates admission, session checks, transport, cache, transfers, reporting and disposal. A second adapter would need to reproduce much of that policy today.

## 2. Scope and evidence

- Reviewed the 40 production Dart files using import analysis and targeted control-flow inspection. Checked relevant contracts against README and both test files. All abbreviated source paths below start in `lib/src/` unless explicitly rooted elsewhere.
- Used the installed user-level `dart-lang/skills@dart-run-static-analysis` analysis workflow. Verified `analysis_options.yaml:1–6` includes recommended lints and enables strict casts, inference and raw types. Ran `dart analyze --fatal-infos .` at the project root using Flutter's bundled Dart SDK. Exit 0, 18.366 seconds, no diagnostics. No fixes, formatting or configuration changes.
- [Phase 1.1 baseline](01_project_baseline.md) supplies the seven passing VM tests, 16.39% reported line coverage and 759 explicit exported declarations. Those results were not remeasured here. No new tests, fault injection, live traffic or platform runs. Static analysis does not prove asynchronous ordering or persistence guarantees.
- **Confirmed** describes an observable source property. **Potential** describes a conditional consequence that still requires runtime evidence. Severity estimates impact if the named preconditions hold. No critical issue established.

## 3. Dependency structure

Count one node per non-part library in lib/src. Treat dio_request_options and dio_request_outcome as parts of dio_client. Exclude the root export barrel, SDK, package imports and re-exports from local edge counts. Resolve each relative import against its owner and deduplicate ordered pairs. Select platform_io for IO and platform_stub otherwise, retaining both files in the inventory. Traverse each node's outgoing edges to find reachability and returns to the starting node. Count direct Dio use separately by package import.

| Measure | IO | Non-IO |
|---|---:|---:|
| Internal library nodes | 37 | 37 |
| Distinct local import edges | 109 | 109 |
| Nodes in import cycles | 0 | 0 |
| Direct Dio importers | 14 | 14 |
| Direct or indirect Dio importers, including self | 30 | 30 |

| Library | Direct local imports | Other local libraries reachable | Responsibility |
|---|---:|---:|---|
| dio_client.dart | 21 | 28 | Logical request and transport owner |
| transfer/dio_file_transfer_client.dart | 14 | 35 | Upload assembly and download completion |
| reliability/runner.dart | 10 | 13 | General attempt loop |
| cache/cache_runtime.dart | 10 | 14 | Cache eligibility, validation and publication |

Most imported files are errors.dart (11), observability/events.dart (10), auth/contracts.dart and transfer/transfer_errors.dart (6 each). Reachability is an architectural dependency measure. It does not estimate runtime loading or bundle size.

```mermaid
flowchart TD
  API[ApiClient] --> CC[Cache contracts]
  CC --> E[Failures and DioErrorMapper]
  E --> D[Dio]
  FT[DioFileTransferClient] --> C[DioApiClient]
  C --> CR[CacheRuntime]
  CR --> S[CacheStore]
  C --> R[RequestExecution]
  R --> F[fetchAttempt]
  F --> D
  C --> A[AuthInterceptor]
  A --> H[RefreshCoordinator]
  H --> AS[AuthSession]
  A --> F
  C --> O[Observation and correlation]
  FT --> W[TransferWriteSession]
```

Selected dependencies and calls only. Runtime interceptor re-entry through Dio is possible despite the acyclic import graph.

## 4. Request paths and invariants

| Stage | Actual behavior | Source |
|---|---|---|
| Admission | Reject a closed client, subscribe to cancellation, register pending work and start timing. Capture the installed authentication lease and generation. | dio_client.dart:201–247 |
| Composition | Merge base, provider and request headers. Build Dio options, constrain correlation by origin, snapshot eligible replay data and apply retry overrides. | dio_request_options.dart:4–129, replay.dart:4–45 |
| Policy | Create a runner with logical cancellation and a session identity check. Transfers prepare their own body or stream and bypass HTTP caching. Disabled cache-only requests fail. | dio_client.dart:263–328 |
| Cache lookup | Evaluate destination, credentials, replay policy and scope. Eligible cache-only or fresh cache-first reads may finish without a Dio attempt. | dio_client.dart:329–398, cache/cache_runtime.dart:76–98,400–420 |
| Transport | Copy options per attempt, rebuild transfer bodies when required and dispatch. A 401 can trigger a separate authenticated replay inside Dio. | reliability/runner.dart:116–149, auth/interceptor.dart:350–411 |
| Recovery | General retry excludes 401 and selected failures, honors replay policy, delay limits, Retry-After and elapsed budget. Eligible offline fallback runs after the network closure fails. | reliability/runner.dart:72–109,149–210, cache/cache_runtime.dart:438–453 |
| Delivery | Recheck session and cache revision, decode or consume, release transfer responses, refresh credential checks, commit cache and record outcome. | dio_client.dart:399–440, cache/cache_runtime.dart:691–759 |
| Exit | Report availability and failure, release outstanding responses and detach cancellation, session and adapter state. Last active request can release shared leases. | dio_client.dart:441–511 |

### Session, retry and cache consistency

The logical request carries a session stamp across shallow copies of Dio extras. Authentication consumes the replay allowance before waiting for refresh. The runner counts general retries separately. Counting only retries understates wire attempts. The attempt observer is installed before authentication so the initial 401 can be recorded separately (dio_client.dart:177–192, observability/tracker.dart:98–110).

AuthSession serializes provider operations and checks generations around refresh publication (auth/session.dart:73–108,154–168). RefreshCoordinator reuses an in-flight future for a generation and rechecks the current tokens before invoking the handler (auth/session.dart:178–248). This coordination belongs to an AuthenticationConfig instance. Two independent configurations do not share one flight solely because they point at the same storage (auth/interceptor.dart:22–43, README.md:364–379).

Cache delivery checks revisions before decoding and again at commit. A supplied store must compare revision, expected entry identity and the final validity callback atomically (cache/cache_store.dart:3–25). MemoryCacheStore implements the write guard synchronously within its isolate. The revision is store-wide. Invalidating another key can conservatively reject an otherwise usable read. Distinguish such misses from transport failures in future measurements.

## 5. Ownership and completion

| Resource | Owner and release rule | Evidence |
|---|---|---|
| Dio | An internally created Dio is closed and its pending logical work cancelled. Injected Dio stays caller-owned and active work can drain. | dio_client.dart:74–77,489–511 |
| Shared interceptors | Leases survive individual borrowers. Managed authentication is removed after the last lease. A manually installed auth interceptor remains caller-owned. | auth/interceptor.dart:119–135, observability/shared_interceptor.dart:5–19 |
| Cache | Closing prevents new publication. Release clears only the internal store. | cache/cache_runtime.dart:67–75,738–752 |
| Transfer facade | usingClient borrows the logical client. Closing the facade closes only an owned client. | transfer/dio_file_transfer_client.dart:22–54,482–486 |
| Adapter and stream | A temporary wrapper holds leases. The last release restores the delegate only when the wrapper is still installed. Gates defer stream reads and disposal cancels unopened sources. | transfer/response_adapter.dart:9–55, transfer/response_gate.dart:13–33 |
| Download destination | Validate range and size, optionally call the consumer validator, commit, cancel the reader and abort incomplete sessions. A caller-owned sink cannot guarantee rollback. | transfer/dio_file_transfer_client.dart:305–418, transfer/write_session.dart:3–10 |
| Native paths | A normalized in-isolate set protects target and partial paths. Staging and backup use the target's parent. This does not coordinate independent isolates or processes. | transfer/platform_io.dart:12–81,127–181 |

A successful filesystem publication, logical request success and completion of cleanup are separate events. README.md:891–897 acknowledges that cancellation cannot retract a completed publication. Consumers need to distinguish a failed transfer from a transfer whose file exists but whose cleanup failed.

## 6. Prioritized findings

### A12-01 · High · Potential · Failed rollback can lose the original file

**Transfer storage.** transfer/platform_io.dart:127–181 and transfer/dio_file_transfer_client.dart:375–415.

1. With overwrite enabled, the existing target moves to a backup inside the staging directory.
2. Publication fails. If restoring the backup also fails, the backup may be the only original copy left in that directory.
3. The caller has not finalized the session and calls abort. Its cleanup recursively deletes the directory without first establishing that the backup was restored.

**Impact.** A second filesystem error followed by successful cleanup could erase the recoverable original. A normal successful overwrite does not demonstrate this failure. **Next decision.** Require the old target or a retained recoverable backup after any failed replacement. Validate failure at each rename and cleanup boundary using disposable fixtures before changing storage behavior.

### A12-02 · High · Potential · Delayed cache deletion can discard a newer entry

**Cache concurrency.** cache/cache_runtime.dart:422–441,527–543,555–565,725–735, cache/cache_store.dart:15–21 and cache/memory_cache_store.dart:27–45,61–65.

Request A reads entry E and waits for the network. Request B replaces E with F under the same key. Ordinary successful writes compare identity but do not increment the store revision. A receives a non-storable 200 and calls delete by key because it had a candidate. That operation can remove F. A revision check alone would not distinguish E from F.

**Impact.** A newer offline representation may disappear and unrelated pending operations may fail revision checks. This trace concerns availability, with no demonstrated cross-user disclosure. **Next decision.** Specify whether the response invalidates the resource globally or just the observed representation. Evaluate conditional deletion against store compatibility and HTTP invalidation semantics before changing the interface.

### A12-03 · Medium · Confirmed control-flow gap · Injected clock can bypass cleanup

**Client lifecycle.** timing.dart:2–4 and dio_client.dart:72,207–223,478–499.

The client subscribes, adds pending work and increments the active counter before reading the injected clock. The protected region starts after the read. A throwing elapsed getter exits without detaching the subscription or decrementing the counter. The default stopwatch has no observed failure.

**Impact.** A client can retain pending state and delay release of shared interceptors indefinitely. **Next decision.** Define a registration invariant that every acquired resource has a cleanup path even when a supplied collaborator throws. Validate with a failing clock and shared Dio.

### A12-04 · Medium · Confirmed · Core models transitively import Dio

**Public contracts.** client.dart:1–2,25, cache/cache_config.dart:3–6, errors.dart:1,201–206, reliability/retry.dart:5, auth/contracts.dart:3,142–143 and lib/netora.dart:4–28.

ApiClient reaches Dio through NetworkResponse.cache, cache configuration and the combined failures/mapper library. Retry policy also imports that library. The default auth failure policy explicitly inspects Dio exceptions. The root barrel exports adapter types alongside contracts.

**Impact.** A new transport can implement the client signature but still inherits dependency and policy coupling. **Next decision.** Classify pure failures, adapter mapping and optional response metadata separately. Preserve existing barrel identifiers during any future internal separation. Moving files alone will not remove the manifest dependency.

### A12-05 · Medium · Confirmed · Multiple policies share one request implementation

**Orchestration.** dio_client.dart:201–486, auth/interceptor.dart:231–259, reliability/runner.dart:116–210 and cache/cache_runtime.dart:400–453.

The client coordinates cache eligibility, auth policy lookup, delivery checks, timing, transfer control and logical completion. Authentication policy can be evaluated before cache lookup and again in a network attempt. A stateful policy or changing context could yield different results. A fresh cache hit skips the interceptor entirely.

**Impact.** Policy changes can diverge across cache hits, retries and network dispatch. **Next decision.** Define which facts are immutable per logical request and which must be rechecked at each destination. Preserve per-attempt trust checks. Compare cold, warm and revalidated request traces before extracting any stage.

### A12-06 · Medium · Potential · Partial constructor setup can retain shared leases

**Transport ownership.** dio_client.dart:102–138,177–192 and auth/interceptor.dart:119–135.

Authentication can be installed and retained before observer and correlation registration. Both later steps assume a single matching existing interceptor when any are present. Duplicate matching instances on externally configured Dio can cause a throw after earlier acquisitions. No constructed client is returned for the caller to close. These internal types are outside the ordinary public barrel.

**Impact.** An unusual shared transport configuration can retain registrations after failed construction. **Next decision.** Define acceptable interceptor multiplicity and require construction failure to leave borrowed transports unchanged. Check duplicate and partially configured transports.

### A12-07 · Low · Confirmed · Availability callbacks share failure handling

**Error reporting.** dio_client.dart:441–450 and dio_request_outcome.dart:3–31.

The structured availability callback and message callback share a try block. A synchronous exception in the first prevents the second from running. The original request error remains protected.

**Impact.** Consumers using both mechanisms can receive incomplete notification. **Next decision.** Specify whether callbacks are independent or alternatives and validate ordering when one throws.

## 7. Public API and compatibility decisions

| Boundary | Representative APIs | Review constraint |
|---|---|---|
| Consumer request contract | ApiClient, NetworkResponse, RequestConfig, RequestCancellation | Preserve method signatures, decoder exceptions, cancellation semantics and response metadata. |
| Policy and extension points | TokenProvider, TokenRefreshHandler, RetryPolicy, CacheStore, TransferWriteSession | Adding a required member can break third-party implementations. Assess optional capabilities before changing interfaces. |
| Transport integration | createDio, DioApiClient, DioErrorMapper, AuthInterceptor, DioFileTransferClient | Document injected ownership, interceptor ordering and adapter requirements. Retain the current exports until a migration decision. |
| Exposed implementation choices | AuthInterceptor.retainForClient, RefreshCoordinator, CacheControl | Identify supported consumers before hiding or narrowing any member. |
| Internal coordination | RequestExecution, CacheOperation, TransferExecution, ResponseGate | Preserve behavior through public assertions. Separate tests for internals from compatibility guarantees. |

## 8. Validation plan for an approved follow-up

| Priority | Scenario | Required observable outcome | Existing evidence |
|---|---|---|---|
| P0 | Replacement fails, restore fails, cleanup succeeds | Original bytes remain recoverable and failure retains recovery context | test/transport_lifecycle_test.dart:66 exercises ordinary path operations only |
| P0 | Two responses for one cache key complete in reverse order | Explicit invalidation policy determines final identity. Unrelated writes remain explainable. | No focused baseline test |
| P0 | Concurrent 401s, logout during refresh, delayed token write | One flight per shared coordinator and generation, no old-session success after logout | No focused baseline test |
| P1 | Throwing clock, duplicate registrations, close during work | All acquired leases balanced. Borrowed Dio remains usable. | test/transport_lifecycle_test.dart:13 checks repeated lease release only |
| P1 | 401 replay followed by 429 and cancellation during delay | Bounded attempts, one logical outcome, no dispatch after cancellation | test/request_options_test.dart:70 covers pre-cancellation only |
| P1 | 206, ignored range, 416, corrupt prefix and late cancellation | Validate before publication, release every gate and report cleanup separately | test/transport_lifecycle_test.dart:35,53,66 checks components |
| P1 | Cache hit versus network with auth exclusions and changed destination | Consistent scope rules and per-attempt destination checks | test/request_options_test.dart:60 checks correlation stripping |
| P2 | Browser and IO adapters with the same portable request | Record explicit differences in redirects, streaming, CORS and native paths | JS compile evidence only for two examples, browser target absent |
| P2 | Both availability callbacks installed, first callback throws | Preserve original failure and enforce documented notification semantics | No focused baseline test |

## 9. Recommended sequence

1. Decide the recovery, cache invalidation and ownership invariants for A12-01 through A12-03. Record expected end states before adding fault-injection tests.
2. Capture behavior at the public boundary before considering smaller internal stages. Include the session, retry and cache interactions above.
3. Review the export inventory and compatibility costs before separating transport-neutral failures from Dio mapping. Compare the same import graph, baseline API and coverage after any separately authorized change.

This phase produced an assessment only. No implementation, tests, dependencies, release settings or existing reports were edited.
