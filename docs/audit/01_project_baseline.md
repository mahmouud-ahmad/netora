# Netora · Phase 1.1 baseline and inventory

27 December 2026 · Windows workspace snapshot · assessment only

## 1. Executive summary

All seven VM tests pass and analysis and formatting are clean. The suite exercised **456 of 2,783 reported production lines (16.39%)**. No recorded line in the Dio file transfer client or authentication interceptor ran. Only three of 759 explicit exported declarations have attached Dart documentation. The repository already uses Netora. The immediate release decisions concern ownership and licensing, evidence for reliability claims and the scope of the stable API.

## 2. Project identity

`pubspec.yaml:1–6` declares **netora 0.5.0**, SDK `>=3.13.0 <4.0.0`, `publish_to: none`. Current description emphasizes Dio. Target repository and package are `netora`, target version 1.0.0. The supplied creator and maintainer is Mahmoud Ahmad. This attribution has not been independently established as a rights grant.

> Netora is a modular, transport-independent networking library for Dart and Flutter, designed for secure, reliable, and scalable communication.

Proposed slogan “Networking, engineered for reliability.” Both statements are release goals. Only the contract layer currently has substantial separation from Dio.

## 3. Environment and reproduction

Windows NT 10.0.26300 x64, PowerShell, Git 2.55.0.windows.5. Working directory `E:\[redacted parent]\netora` (local audit context only). Flutter stable 3.47.1 revision 6655482ec0 includes Dart stable 3.13.1 and DevTools 2.60.0. README.md:15 cites development on 3.13.5. Standard Pub hosted resolution via pub.dev with user-local Pub cache, no source overrides or custom registry in the manifest. No PUB_ or DART_ variables observed in the inspection shell. VM test runner, analyzer, formatter, JS compiler and transitive coverage 1.15.1 available. No project coverage threshold or CI configuration.

Recreate in an empty scratch directory by copying lib, test, example, tool, README.md, .gitignore, analysis_options.yaml, pubspec.yaml and the **existing ignored pubspec.lock**. Exclude generated directories. Run the following in order. Durations use wall time including startup and output capture. Initial restricted dart --version via the Flutter wrapper stalled and was stopped before returning a version (no exit or duration available for that attempt). Retried with SDK/cache and network access. The Flutter wrapper completed. Coverage conversion and compilation used the same SDK bin first on PATH. The SDK update notice was informational. No updates applied.

| Command | Exit | Seconds | Status | Output and limits |
|---|---|---|---|---|
| `dart --version` | 0 | 0.896 | Passed | 3.13.1 stable windows_x64 |
| `flutter --version` | 0 | 32.784 | Passed | 3.47.1 stable, update offered |
| `dart pub get` | 0 | 7.807 | Passed | Resolved, 17 newer versions reported, lock identical |
| `dart pub deps` | 0 | 1.088 | Passed | 50 external packages, graph below |
| `dart pub outdated` | 0 | 4.843 | Passed | 17 locked packages upgradable |
| `dart analyze --fatal-infos` | 0 | 4.212 | Passed | No issues |
| `dart format --output=none --set-exit-if-changed .` | 0 | 1.410 | Passed | 48 inspected, 0 changed, formatter 0.17 s |
| `dart test --reporter expanded --coverage=coverage` | 0 | 11.268 | Passed | +7, all passed, reporter 00:02 |
| `dart run coverage:format_coverage --lcov --in=coverage --out=coverage/lcov.info --report-on=lib` | 0 | 1.745 | Passed | LCOV generated, no diagnostic |
| `dart compile js example/caching.dart -o caching.js` | 0 | 5.041 | Passed | 1,084,334 JS characters |
| `dart compile js example/file_transfer.dart -o transfer.js` | 0 | 5.096 | Passed | 1,136,670 JS characters |

No errors or warnings in completed checks beyond version notices above. No automatic fixes. Lock SHA-256 before and after resolution `B3AF12B745C1A6F62C10EF10F7ED29DFC9A6342B5B8B8D88F18C8CDCC605D192`. A fresh checkout alone will not reproduce ignored pins.

## 4. Git repository status

Branch `main` at `e89e540b3028dec597a3d1f75596ada6778f24d6`, origin basename netora, URL withheld. Before reporting, 52 tracked files, no staged or unstaged tracked changes, only untracked `desktop.ini`. Ignored .dart_tool/, build/ and pubspec.lock. No checkout, reset, staging, remote change or commit. SHA-256 matched for all 48 original Dart files before and after the checks. The original lock remained unchanged.

## 5. Project inventory

40 production Dart files, two test suites, five standalone Dart examples, one Dart browser harness and one Markdown document before this report. 48 Dart files in all. Root configuration comprises pubspec.yaml, analysis_options.yaml and .gitignore. No tracked code generation outputs, generated parts, vendored packages, native projects or additional build scripts. The two Dio parts are handwritten. No separate fixtures directory.

## 6. Directory structure

Complete pre-report working tree excluding Git internals. Generated entries are local, excluded from all source measures. Paths below are relative to the project root.

```text
.dart_tool/
  extension_discovery/
    vs_code.json
  pub/
    bin/
      test/
        test.dart-3.13.1.snapshot
        test.dart-3.13.5.snapshot
  test/
    incremental_kernel.Ly9AZGFydD0zLjEz
  package_config.json
  package_graph.json
build/
  native_assets/
    windows/
      native_assets.json
  test_cache/
    build/
      35b90b45ffa4422d6b6498261559cb0d.cache.dill.track.dill
  unit_test_assets/
    shaders/
      ink_sparkle.frag
      stretch_effect.frag
    AssetManifest.bin
    FontManifest.json
    NOTICES.Z
    NativeAssetsManifest.json
  caching.js
  caching.js.deps
  caching.js.map
  file_transfer.js
  file_transfer.js.deps
  file_transfer.js.map
example/
  authentication.dart
  caching.dart
  file_transfer.dart
  main.dart
  reliability.dart
lib/
  src/
    auth/
      contracts.dart
      interceptor.dart
      session.dart
    cache/
      cache_config.dart
      cache_control.dart
      cache_controller.dart
      cache_entry.dart
      cache_key.dart
      cache_runtime.dart
      cache_store.dart
      memory_cache_store.dart
    observability/
      correlation_guard.dart
      events.dart
      shared_interceptor.dart
      tracker.dart
    reliability/
      retry.dart
      retry_after.dart
      runner.dart
    transfer/
      dio_file_transfer_client.dart
      execution.dart
      file_transfer_client.dart
      platform_io.dart
      platform_stub.dart
      response_adapter.dart
      response_gate.dart
      transfer_destination.dart
      transfer_errors.dart
      transfer_models.dart
      transfer_source.dart
      write_session.dart
    cancellation.dart
    client.dart
    config.dart
    dio_client.dart
    dio_request_options.dart
    dio_request_outcome.dart
    errors.dart
    replay.dart
    timing.dart
  netora.dart
test/
  request_options_test.dart
  transport_lifecycle_test.dart
tool/
  cache_xhr_audit.dart
.gitignore
README.md
analysis_options.yaml
desktop.ini
pubspec.lock
pubspec.yaml
```

## 7. Module inventory

Rows describe code present at this revision. **Tested** means the named path has a focused assertion, **partial** marks a limited implementation or limited exercise, **unverified** means the behavior has source evidence only. File stems resolve under lib/src with .dart appended. R and L refer to request_options_test and transport_lifecycle_test under test. Example stems resolve under example. Documentation numbers refer to README.md. For exact dependencies and internal symbols see the file map below, and for all exported members see §14. Shared features use the same physical files and therefore share coverage in §13.

| Capability | Source anchors | Entry and collaborators | Tests, related example, docs | Evidence and boundary |
|---|---|---|---|---|
| HTTP and transport abstraction | client:29–51, config:4–16 | ApiClient.request and six helpers → NetworkResponse, config and cache metadata | R43, main, 47–127 | Tested GET only, no second implementation |
| Request settings and decoding | config:19–144, client:5 | NetworkConfig, RequestConfig, TimeoutConfig, ResponseDecoder → cancellation | R43, main, 47–127 | Partial, no decode failure matrix |
| Dio and request lifecycle | dio_client:38–195,489–512, dio_request_options:3, dio_request_outcome:1 | createDio, DioApiClient → _request, options and outcome parts, auth, cache, retry, events | R43, L13, main, 203–234 | Partial, borrowed vs owned shutdown needs review |
| Failures and backend parsing | errors:48–281 | NetworkException, DioErrorMapper.map → redaction, status and timeout mapping | R70 cancellation only, main, 128–175 | Partial, mapping branches unverified |
| Cancellation | cancellation:3, dio_client:514 | RequestCancellation → _LogicalCancellation, transport token | R70, L35 stream, main, 176–202 | Tested preflight, pending retries unverified |
| Replay | replay:4–45, auth/interceptor:350 | request settings → snapshotBody, isReplayableBody, fetchAttempt | No focused test, authentication, 406–437 | Partial, requires repeatable bodies |
| Authentication and origin policy | auth/contracts:6–192, auth/interceptor:22–412 | AuthenticationConfig, AuthInterceptor → policy, _RequestState, replay | No focused test, authentication, 262–363 and 438–487 | Unverified, consumer supplies storage |
| Refresh and session lifecycle | auth/session:15–277, auth/contracts:37–49 | AuthSession, RefreshCoordinator.refresh → generation checks and shared flight | None, authentication, 312–405 | Unverified under concurrent logout |
| Retries and scheduling | reliability/retry:1, runner:72–116 in same folder | RetryConfig, RetryPolicy → RequestExecution, replay and budget | None, reliability, 530–647 | Partial, opt-in and policy bounded |
| Rate limits | reliability/retry_after:5–18, reliability/runner:116 | RetryAfterParser.parse → retry timing and HTTP dates | None, reliability, 578–606 | Partial, no global quota management |
| Events, logging and metrics | observability/events:1, observability/tracker:1, timing:1 | ObservabilityConfig, MonotonicClock → RequestObservation and delivery | L13 lease only, reliability, 648–704 | Partial, event accuracy unverified |
| Correlation and resource leases | observability/correlation_guard:1, observability/shared_interceptor:5 | CorrelationConfig → guard and SharedInterceptor.retain | R43/60, L13, reliability, 648–704 | Tested stripping and lease release, redirect chains unverified |
| HTTP caching and validation | cache/cache_config:87, cache/cache_control:4, cache/cache_runtime:76–98 | CacheConfig, CacheControl → CacheOperation, replay and origin checks | None, caching, 1012–1119 | Partial, restricted GET/HEAD subset |
| Cache keys and separation | cache/cache_key:25–99 | HmacCacheKeyStrategy, CacheScopeStrategy → crypto, session scopes | None, caching, 1153–1180 | Unverified isolation, keys do not encrypt payloads |
| Storage and invalidation | cache/cache_store:12, cache/cache_entry:10, cache/memory_cache_store:6, cache/cache_controller:6 | CacheStore, MemoryCacheStore, CacheController → entry and revision handling | None, caching, 1120–1152 | Partial, persistence consumer supplied |
| Offline fallback | cache/cache_runtime:446–452,777 | CacheRequestSettings → eligibleOfflineFailure, stored candidate | None, caching, 1181–1209 | Partial, no connectivity monitor |
| Uploads and source streams | transfer/file_transfer_client:1, transfer/dio_file_transfer_client:57–245, transfer/transfer_source:4 | FileTransferClient.upload, UploadRequest → Dio multipart and raw sources | None, file_transfer, 737–813 | Unverified stream replay |
| Downloads and streaming | transfer/dio_file_transfer_client:246–385, transfer/response_gate:1, transfer/response_adapter:1 | download, TransferDestination → adapter, gate, execution and write session | L35/53/66, file_transfer, 814–920 | Partial, gate verified separately |
| Resume and integrity | transfer/dio_file_transfer_client:261–267,362–378,427–476 | DownloadResume, validateIntegrity → range plan and precommit checks | L66 local resume only, file_transfer, 921–979 | Partial, caller validator, HTTP 206/416 untested |
| Platform I/O and cleanup | transfer/platform_io:1, transfer/platform_stub:4, transfer/transfer_destination:3–7, transfer/transfer_errors:1 | fromPath, TransferWriteSession → native session or stub, TransferException | L66, file_transfer portable demo, 980–1011 | Tested Windows temporary path, no browser path support |

### Per-file implementation map

Directives include imports, exports and parts, grouped by source. Bare stems omit .dart. Relative paths resolve from the file. Non-exported top-level declarations include hidden names and private helpers. A dash means none.

| Source | Direct references | Internal top level |
|---|---|---|
| `lib/netora.dart` | `src/client`, `src/config`, `src/errors`, `src/cancellation`, `src/dio_client`, `src/transfer/file_transfer_client`, `src/transfer/dio_file_transfer_client`, `src/transfer/transfer_models`, `src/transfer/transfer_source`, `src/transfer/transfer_destination`, `src/transfer/transfer_errors`, `src/auth/contracts`, `src/auth/session`, `src/reliability/retry`, `src/reliability/retry_after`, `src/observability/events`, `src/timing`, `src/auth/interceptor`, `src/cache/cache_config`, `src/cache/cache_key`, `src/cache/cache_entry`, `src/cache/cache_store`, `src/cache/memory_cache_store`, `src/cache/cache_control`, `src/cache/cache_controller` | — |
| `lib/src/auth/contracts.dart` | `../errors`, `package:dio/dio` | — |
| `lib/src/auth/interceptor.dart` | `dart:async`, `package:dio/dio`, `../errors`, `../replay`, `../transfer/execution`, `contracts`, `session` | `cacheAuthenticationDestinationAllowed:13`, `_RequestState:74`, `_SessionStamp:95` |
| `lib/src/auth/session.dart` | `dart:async`, `package:dio/dio`, `../errors`, `contracts` | `_refreshOperationKey:8`, `isRefreshOperation:12`, `_sameTokens:172` |
| `lib/src/cache/cache_config.dart` | `dart:async`, `../errors`, `../observability/events`, `cache_key`, `cache_store` | — |
| `lib/src/cache/cache_control.dart` | `../reliability/retry_after` | `cacheHttpDate:108`, `cacheFreshness:112` |
| `lib/src/cache/cache_controller.dart` | `cache_config`, `cache_store`, `../observability/events` | — |
| `lib/src/cache/cache_entry.dart` | `dart:convert`, `dart:typed_data`, `../observability/events`, `cache_control` | `cacheHeaderNames:120` |
| `lib/src/cache/cache_key.dart` | `dart:convert`, `dart:math`, `package:crypto/crypto`, `../observability/events` | — |
| `lib/src/cache/cache_runtime.dart` | `dart:convert`, `dart:typed_data`, `package:dio/dio`, `../errors`, `../auth/contracts`, `../replay`, `cache_config`, `cache_control`, `cache_controller`, `cache_entry`, `cache_key`, `cache_store`, `memory_cache_store` | `sensitiveCacheName:17`, `CacheRuntime:22`, `_header:201`, `CacheOperation:208`, `lowerHeaders:763`, `singleHeader:771`, `validEtag:773`, `stripWeak:775`, `eligibleOfflineFailure:777`, `safePayload:786` |
| `lib/src/cache/cache_store.dart` | `cache_entry` | — |
| `lib/src/cache/memory_cache_store.dart` | `cache_entry`, `cache_store` | — |
| `lib/src/cancellation.dart` | — | — |
| `lib/src/client.dart` | `config`, `cache/cache_config` | — |
| `lib/src/config.dart` | `cancellation` | — |
| `lib/src/dio_client.dart` | `package:dio/dio`, `client`, `config`, `errors`, `auth/interceptor`, `auth/contracts`, `auth/session`, `cancellation`, `reliability/retry`, `reliability/runner`, `observability/events`, `observability/tracker`, `observability/correlation_guard`, `replay`, `timing`, `transfer/execution`, `transfer/response_adapter`, `transfer/transfer_errors`, `cache/cache_config`, `cache/cache_key`, `cache/cache_controller`, `cache/cache_runtime`, `dio_request_options`, `dio_request_outcome` | `executeTransfer:29`, `_responseType:53`, `_LogicalCancellation:514` |
| `lib/src/dio_request_options.dart` | `dio_client` | `_RequestOptions:3` |
| `lib/src/dio_request_outcome.dart` | `dio_client` | `_recordOutcome:3`, `_failureCategory:33` |
| `lib/src/errors.dart` | `package:dio/dio` | `_AuthenticationProgrammingFailure:41`, `authenticationProgrammingFailure:48`, `_sensitiveKey:59`, `_redactParsedError:64` |
| `lib/src/observability/correlation_guard.dart` | `package:dio/dio`, `events`, `shared_interceptor` | `correlationMetadataKey:6`, `CorrelationGuardState:9`, `CorrelationGuardInterceptor:29` |
| `lib/src/observability/events.dart` | `dart:async`, `dart:math` | `deliverSafe:175` |
| `lib/src/observability/shared_interceptor.dart` | `package:dio/dio` | `SharedInterceptor:5` |
| `lib/src/observability/tracker.dart` | `package:dio/dio`, `../timing`, `events`, `shared_interceptor` | `observationMetadataKey:7`, `RequestObservation:10`, `_Attempt:92`, `AttemptObserverInterceptor:101` |
| `lib/src/reliability/retry.dart` | `dart:async`, `dart:math`, `../cancellation`, `../errors` | — |
| `lib/src/reliability/retry_after.dart` | `retry` | — |
| `lib/src/reliability/runner.dart` | `package:dio/dio`, `../auth/contracts`, `../errors`, `../replay`, `../timing`, `../cancellation`, `../observability/events`, `../observability/tracker`, `retry`, `retry_after`, `../transfer/execution` | `RequestExecution:15` |
| `lib/src/replay.dart` | `package:dio/dio` | `isReplayableBody:4`, `snapshotBody:21`, `fetchAttempt:44` |
| `lib/src/timing.dart` | — | `elapsedSince:14` |
| `lib/src/transfer/dio_file_transfer_client.dart` | `dart:async`, `package:dio/dio`, `../auth/contracts`, `../auth/interceptor`, `../config`, `../dio_client`, `../errors`, `../observability/events`, `../reliability/retry`, `../timing`, `execution`, `file_transfer_client`, `transfer_destination`, `transfer_errors`, `transfer_models`, `transfer_source` | `_DownloadPlan:489`, `_TransferState:495` |
| `lib/src/transfer/execution.dart` | `dart:async`, `package:dio/dio`, `../errors`, `response_gate`, `transfer_errors` | `transferExecutionKey:9`, `TransferExecution:12`, `TransferControl:74` |
| `lib/src/transfer/file_transfer_client.dart` | `transfer_models` | — |
| `lib/src/transfer/platform_io.dart` | `dart:io`, `write_session`, `transfer_errors` | `sourceLength:6`, `sourceRead:8`, `fileDestination:9`, `_activePaths:12`, `_FileDestination:14`, `_FileSession:84` |
| `lib/src/transfer/platform_stub.dart` | `write_session`, `transfer_errors` | `sourceLength:4`, `sourceRead:6`, `fileDestination:8` |
| `lib/src/transfer/response_adapter.dart` | `dart:async`, `dart:typed_data`, `package:dio/dio`, `execution`, `response_gate` | `retainResponseAdapter:10`, `TransferResponseAdapter:28` |
| `lib/src/transfer/response_gate.dart` | `dart:async`, `dart:typed_data` | `ResponseGate:4` |
| `lib/src/transfer/transfer_destination.dart` | `dart:async`, `platform_stub`, `platform_io`, `transfer_errors`, `write_session`, `write_session` | `_PathDestination:29`, `_MemorySession:78`, `_WriterSession:129` |
| `lib/src/transfer/transfer_errors.dart` | `../errors` | `transferIo:42` |
| `lib/src/transfer/transfer_models.dart` | `dart:async`, `../config`, `../client`, `../observability/events`, `transfer_source`, `transfer_destination`, `../reliability/retry_after` | `safePartName:61`, `emitTransfer:267` |
| `lib/src/transfer/transfer_source.dart` | `platform_stub`, `platform_io` | — |
| `lib/src/transfer/write_session.dart` | — | `OpenFileSession:12` |

## 8. Source code metrics

Count physical lines with Python splitlines, without a phantom trailing line. After stripping whitespace, empty lines are blank, lines beginning // or /* are comment-only (one single-line block in dio_request_options.dart:117, no multiline blocks), everything else including inline comments is code. Include handwritten parts, barrel and conditional implementations. Exclude all other directories from production.

| Scope | Files | Physical | Code | Blank | Comment |
|---|---|---|---|---|---|
| Production | 40 | 6366 | 5806 | 347 | 213 |
| Tests | 2 | 177 | 171 | 6 | 0 |
| Examples | 5 | 509 | 475 | 28 | 6 |
| Tool | 1 | 104 | 101 | 1 | 2 |

Parsed each lib Dart unit using analyzer 10.2.0 parseString. Walk unit declarations, type members and enum constants, splitting each field or top-level variable list. Exclude imports, locals, parameters, inherited/synthetic members and implicit constructors. A declaration with a leading underscore on itself or its owner is private by this counting convention. The remainder includes symbols in internal libraries. Export visibility is measured separately.

1,128 explicit declarations, 920 public by name and owner, 208 private or private-owned. 134 classes including 19 abstract, of which 12 are abstract interface classes. 20 enums, one private extension, zero extension types, one mixin. Counts below are disjoint.

| Syntax | Production | Exported |
|---|---|---|
| field | 442 | 269 |
| method | 235 | 132 |
| ctor | 126 | 105 |
| class | 115 | 92 |
| value | 86 | 86 |
| function | 38 | 3 |
| get | 26 | 22 |
| enum | 20 | 20 |
| const | 14 | 7 |
| abstract interface class | 12 | 12 |
| abstract class | 7 | 7 |
| typedef | 5 | 4 |
| extension | 1 | 0 |
| mixin | 1 | 0 |

## 9. Largest files, classes and methods

Ranked by physical lines. AST spans include signatures and closing delimiters, starting after metadata and documentation. Methods exclude getters and constructors. Files include all whitespace.

| File | Lines | Code |
|---|---|---|
| `lib/src/cache/cache_runtime.dart` | 814 | 777 |
| `lib/src/transfer/dio_file_transfer_client.dart` | 549 | 532 |
| `lib/src/dio_client.dart` | 521 | 497 |
| `lib/src/errors.dart` | 431 | 367 |
| `lib/src/auth/interceptor.dart` | 412 | 373 |
| `lib/src/auth/session.dart` | 277 | 240 |
| `lib/src/transfer/transfer_models.dart` | 270 | 247 |
| `lib/src/reliability/runner.dart` | 214 | 201 |

| Class | Source | Span |
|---|---|---|
| `CacheOperation` | `lib/src/cache/cache_runtime.dart:208–761` | 554 |
| `DioFileTransferClient` | `lib/src/transfer/dio_file_transfer_client.dart:22–487` | 466 |
| `DioApiClient` | `lib/src/dio_client.dart:61–512` | 452 |
| `AuthInterceptor` | `lib/src/auth/interceptor.dart:107–412` | 306 |
| `RequestExecution` | `lib/src/reliability/runner.dart:15–214` | 200 |
| `CacheRuntime` | `lib/src/cache/cache_runtime.dart:22–199` | 178 |
| `AuthSession` | `lib/src/auth/session.dart:25–170` | 146 |
| `RetryAfterParser` | `lib/src/reliability/retry_after.dart:5–123` | 119 |

| Method | Source | Span |
|---|---|---|
| `DioApiClient._request` | `lib/src/dio_client.dart:201–486` | 286 |
| `CacheOperation.run` | `lib/src/cache/cache_runtime.dart:400–568` | 169 |
| `DioFileTransferClient.upload` | `lib/src/transfer/dio_file_transfer_client.dart:57–189` | 133 |
| `DioFileTransferClient._consumeDownload` | `lib/src/transfer/dio_file_transfer_client.dart:305–418` | 114 |
| `AuthInterceptor.onRequest` | `lib/src/auth/interceptor.dart:231–338` | 108 |
| `RequestExecution.run` | `lib/src/reliability/runner.dart:116–213` | 98 |
| `CacheOperation.create` | `lib/src/cache/cache_runtime.dart:570–662` | 93 |
| `DioErrorMapper.map` | `lib/src/errors.dart:206–281` | 76 |

## 10. Static analysis

Zero errors, warnings and infos across every module, example, test and tool. No affected rule, file or line. analysis_options.yaml:1–6 includes package:lints/recommended.yaml and sets strict-casts, strict-inference and strict-raw-types to true. No local rule overrides, exclusions, ignore or ignore_for_file directives found. No suppression to justify. Effective explicit lint lists from installed lints 6.1.0 follow. Documentation presence was assessed separately.

**core.yaml (35)** `avoid_empty_else`, `avoid_relative_lib_imports`, `avoid_shadowing_type_parameters`, `avoid_types_as_parameter_names`, `await_only_futures`, `camel_case_extensions`, `camel_case_types`, `collection_methods_unrelated_type`, `curly_braces_in_flow_control_structures`, `dangling_library_doc_comments`, `depend_on_referenced_packages`, `empty_catches`, `file_names`, `hash_and_equals`, `implicit_call_tearoffs`, `library_annotations`, `no_duplicate_case_values`, `no_wildcard_variable_uses`, `non_constant_identifier_names`, `null_check_on_nullable_type_parameter`, `prefer_generic_function_type_aliases`, `prefer_is_empty`, `prefer_is_not_empty`, `prefer_iterable_whereType`, `prefer_typing_uninitialized_variables`, `provide_deprecation_message`, `secure_pubspec_urls`, `strict_top_level_inference`, `type_literal_in_constant_pattern`, `unintended_html_in_doc_comment`, `unnecessary_overrides`, `unrelated_type_equality_checks`, `use_string_in_part_of_directives`, `valid_regexps`, `void_checks`

**recommended.yaml (58)** `annotate_overrides`, `avoid_function_literals_in_foreach_calls`, `avoid_init_to_null`, `avoid_renaming_method_parameters`, `avoid_return_types_on_setters`, `avoid_returning_null_for_void`, `avoid_single_cascade_in_expression_statements`, `constant_identifier_names`, `control_flow_in_finally`, `empty_constructor_bodies`, `empty_statements`, `exhaustive_cases`, `implementation_imports`, `invalid_runtime_check_with_js_interop_types`, `library_prefixes`, `library_private_types_in_public_api`, `no_leading_underscores_for_library_prefixes`, `no_leading_underscores_for_local_identifiers`, `no_wildcard_variable_uses`, `null_closures`, `overridden_fields`, `package_names`, `prefer_adjacent_string_concatenation`, `prefer_collection_literals`, `prefer_conditional_assignment`, `prefer_contains`, `prefer_final_fields`, `prefer_for_elements_to_map_fromIterable`, `prefer_function_declarations_over_variables`, `prefer_if_null_operators`, `prefer_initializing_formals`, `prefer_inlined_adds`, `prefer_interpolation_to_compose_strings`, `prefer_is_not_operator`, `prefer_null_aware_operators`, `prefer_spread_collections`, `recursive_getters`, `slash_for_doc_comments`, `type_init_formals`, `unnecessary_brace_in_string_interps`, `unnecessary_const`, `unnecessary_constructor_name`, `unnecessary_getters_setters`, `unnecessary_late`, `unnecessary_library_name`, `unnecessary_new`, `unnecessary_null_aware_assignments`, `unnecessary_null_in_if_null_operators`, `unnecessary_nullable_for_final_variable_declarations`, `unnecessary_string_escapes`, `unnecessary_string_interpolations`, `unnecessary_this`, `unnecessary_to_list_in_spreads`, `unnecessary_underscores`, `use_function_type_syntax_for_parameters`, `use_null_aware_elements`, `use_rethrow_when_possible`, `use_super_parameters`

## 11. Formatting

0 of 48 files would change. Output disabled, no writes. No formatting findings.

## 12. Test results

Seven registrations and seven passes, zero failures or skips. Expanded output interleaves concurrent suites and repeats labels. Count comes from the final +7 and the static registrations. One run in 11.268 s including coverage, runner showed 00:02. No flake observed, repeatability unverified.

| Location | Assertion | Classification |
|---|---|---|
| `test/request_options_test.dart:43` | Overrides, immutable defaults, correlation and redirect setting | Dio component |
| `test/request_options_test.dart:60` | Strip caller ID for untrusted origin | Security, Dio component |
| `test/request_options_test.dart:70` | Pre-cancel before dispatch | Dio component |
| `test/transport_lifecycle_test.dart:13` | Reference-counted observer and guard release | Unit |
| `test/transport_lifecycle_test.dart:35` | Cancel unopened stream once | Unit |
| `test/transport_lifecycle_test.dart:53` | Gate defers delivery | Unit |
| `test/transport_lifecycle_test.dart:66` | Path lock, partial resume and publish | Native filesystem integration |

Three isolated unit, three in-process component and one OS integration test by primary boundary. One dedicated origin security case plus redirect and path assertions. No live HTTP integration, measured performance, Flutter widget or runnable browser suite. request_options_test.dart:5–42 uses an InterceptorsWrapper, captured requests and fixed generator. transport_lifecycle_test.dart:8–10,38–70 uses internal classes, stream controllers and temporary storage. No separate mock framework or fixture files. Example-only fake adapters at main:45, authentication:81, reliability:62, file_transfer:96 and caching:7. Demo clock and scheduler at reliability:45–61. Examples were not included in coverage.

## 13. Code coverage

**456/2,783 (16.39%)** reported production lines. Convert the VM suite JSON with the command in §3. For each normalized lib path and LCOV DA line number, count a hit when positive. Sum hits and reported lines before rounding. Group src subdirectories by first folder, root files by stem except Dio parts grouped with their owner. Exclude tests, examples, tools, SDK, dependencies and generated output. No ignore directives used. A dash means no DA denominator, never an assumed pass or zero. Line coverage only. No branch or browser coverage.

| Module | Hit / reported |
|---|---|
| auth | 17/390 (4.36%) |
| cache | 40/747 (5.35%) |
| cancellation | 10/14 (71.43%) |
| client | 5/16 (31.25%) |
| config | 7/50 (14.00%) |
| dio | 171/340 (50.29%) |
| errors | 45/196 (22.96%) |
| lib | — |
| observability | 19/137 (13.87%) |
| reliability | 41/239 (17.15%) |
| replay | 4/27 (14.81%) |
| timing | 3/6 (50.00%) |
| transfer | 94/621 (15.14%) |

| Production file | Hit / reported | Physical lines |
|---|---|---|
| `lib/netora.dart` | — | 28 |
| `lib/src/auth/contracts.dart` | 16/58 (27.59%) | 195 |
| `lib/src/auth/interceptor.dart` | 0/203 (0.00%) | 412 |
| `lib/src/auth/session.dart` | 1/129 (0.78%) | 277 |
| `lib/src/cache/cache_config.dart` | 15/35 (42.86%) | 165 |
| `lib/src/cache/cache_control.dart` | 0/96 (0.00%) | 160 |
| `lib/src/cache/cache_controller.dart` | 1/15 (6.67%) | 29 |
| `lib/src/cache/cache_entry.dart` | 0/71 (0.00%) | 130 |
| `lib/src/cache/cache_key.dart` | 4/33 (12.12%) | 108 |
| `lib/src/cache/cache_runtime.dart` | 14/456 (3.07%) | 814 |
| `lib/src/cache/cache_store.dart` | — | 26 |
| `lib/src/cache/memory_cache_store.dart` | 6/41 (14.63%) | 83 |
| `lib/src/cancellation.dart` | 10/14 (71.43%) | 41 |
| `lib/src/client.dart` | 5/16 (31.25%) | 52 |
| `lib/src/config.dart` | 7/50 (14.00%) | 162 |
| `lib/src/dio_client.dart` | 113/257 (43.97%) | 521 |
| `lib/src/dio_request_options.dart` | 57/66 (86.36%) | 130 |
| `lib/src/dio_request_outcome.dart` | 1/17 (5.88%) | 53 |
| `lib/src/errors.dart` | 45/196 (22.96%) | 431 |
| `lib/src/observability/correlation_guard.dart` | 2/23 (8.70%) | 47 |
| `lib/src/observability/events.dart` | 12/52 (23.08%) | 179 |
| `lib/src/observability/shared_interceptor.dart` | 5/5 (100.00%) | 17 |
| `lib/src/observability/tracker.dart` | 0/57 (0.00%) | 147 |
| `lib/src/reliability/retry.dart` | 18/66 (27.27%) | 205 |
| `lib/src/reliability/retry_after.dart` | 1/66 (1.52%) | 123 |
| `lib/src/reliability/runner.dart` | 22/107 (20.56%) | 214 |
| `lib/src/replay.dart` | 4/27 (14.81%) | 47 |
| `lib/src/timing.dart` | 3/6 (50.00%) | 17 |
| `lib/src/transfer/dio_file_transfer_client.dart` | 0/278 (0.00%) | 549 |
| `lib/src/transfer/execution.dart` | 0/30 (0.00%) | 89 |
| `lib/src/transfer/file_transfer_client.dart` | — | 7 |
| `lib/src/transfer/platform_io.dart` | 65/83 (78.31%) | 184 |
| `lib/src/transfer/platform_stub.dart` | — | 9 |
| `lib/src/transfer/response_adapter.dart` | 0/26 (0.00%) | 60 |
| `lib/src/transfer/response_gate.dart` | 15/15 (100.00%) | 35 |
| `lib/src/transfer/transfer_destination.dart` | 7/60 (11.67%) | 157 |
| `lib/src/transfer/transfer_errors.dart` | 6/18 (33.33%) | 58 |
| `lib/src/transfer/transfer_models.dart` | 1/79 (1.27%) | 270 |
| `lib/src/transfer/transfer_source.dart` | 0/32 (0.00%) | 119 |
| `lib/src/transfer/write_session.dart` | — | 16 |

**Zero recorded hits with measured lines** `lib/src/auth/interceptor.dart`, `lib/src/cache/cache_control.dart`, `lib/src/cache/cache_entry.dart`, `lib/src/observability/tracker.dart`, `lib/src/transfer/dio_file_transfer_client.dart`, `lib/src/transfer/execution.dart`, `lib/src/transfer/response_adapter.dart`, `lib/src/transfer/transfer_source.dart`

**No reported lines** `lib/netora.dart`, `lib/src/cache/cache_store.dart`, `lib/src/transfer/file_transfer_client.dart`, `lib/src/transfer/platform_stub.dart`, `lib/src/transfer/write_session.dart`. Includes the export barrel, contracts and unselected platform stub. No evidence of runtime execution from these entries.

## 14. Public API inventory

**3/759 (0.40%)** with a directly attached analyzer documentationComment. This strict measure counts individual declarations including overrides, fields, enum values, constructors and getters. Ordinary // comments, README prose and inherited text do not qualify. This measures presence only. No @Deprecated or @deprecated found. No exported extensions or mixins.

Read lib/netora.dart:4–28 in order, apply hide clauses, include public part members, then follow transfer_destination.dart:7 show. No implicit default constructors in counts. A constructible class without an explicit constructor also has Dart's implicit unnamed constructor. The following registry lists every counted API by owner, member kind and source line. **+** indicates direct documentation. Every unmarked item lacks it. ctor new denotes unnamed, other ctor entries are named. Exception classes, policies, configurations and response models appear under their defining files.

### lib/src/client.dart

lib/netora.dart:4

| Declaration | Explicit exported members |
|---|---|
| class `NetworkResponse`:5 | ctor `new`:6, field `data`:18, field `statusCode`:19, field `headers`:20, field `requestUrl`:21, field `statusMessage`:22, field `cache`:25 |
| abstract class `ApiClient`:29 | method `request`:30, method `get`:35, method `post`:37, method `put`:39, method `patch`:41, method `delete`:43, method `head`:47, method `close`:51 |

### lib/src/config.dart

lib/netora.dart:5

| Declaration | Explicit exported members |
|---|---|
| enum `NetworkResponseType`:4 | value `json`:4, value `text`:4, value `bytes`:4 |
| enum `HttpMethod`:7 | value `get`:7, value `post`:7, value `put`:7, value `patch`:7, value `delete`:7, value `head`:7 |
| typedef `ResponseDecoder`:10 | — |
| typedef `StatusValidator`:13 | — |
| typedef `NetworkProgressCallback`:16 | — |
| class `TimeoutConfig`:19 | ctor `new`:20, field `connect`:29, field `send`:30, field `receive`:31 |
| class `NetworkConfig`:35 | ctor `new`:36, field `baseUrl`:62, field `timeouts`:63, field `headers`:64, field `contentType`:65, field `responseType`:66, field `followRedirects`:67, field `maxRedirects`:68, field `validateStatus`:69, method `copyWith`:72 |
| class `RequestConfig`:99 | ctor `new`:100, field `headers`:127, field `queryParameters`:128, field `metadata`:129, field `body`:130, field `sendTimeout`:131, field `receiveTimeout`:132, field `responseType`:133, field `contentType`:134, field `followRedirects`:135, field `maxRedirects`:136, field `validateStatus`:137, field `decoder`:138, field `cancellation`:139, field `onSendProgress`:140, field `onReceiveProgress`:141, method `withCancellation`:144 **+** |

### lib/src/errors.dart

lib/netora.dart:6. Hidden `authenticationProgrammingFailure`

| Declaration | Explicit exported members |
|---|---|
| enum `AvailabilityFailure`:3 | value `serverUnavailable`:4, value `unreachable`:5, value `timedOut`:6, ctor `new`:8, field `message`:9 |
| abstract class `NetworkAvailability`:14 **+** | const `serverUnavailable`:15, const `unreachable`:17, const `timedOut`:19, method `messageFor`:22, method `failureFor`:24 |
| class `ParsedError`:151 | ctor `new`:152, field `message`:153, field `details`:154 |
| abstract interface class `ErrorResponseParser`:158 | method `parse`:159 |
| class `NetworkException`:164 | ctor `new`:165, field `message`:173, field `statusCode`:174, field `cause`:175, field `requestUrl`:176, field `details`:177, field `stackTrace`:178, method `toDiagnostics`:182, method `toString`:187 |
| function `safeRequestUrl`:193 | — |
| class `DioErrorMapper`:201 | ctor `new`:202, field `parser`:203, field `validationStatuses`:204, method `map`:206 |
| class `ExceptionContext`:285 | ctor `new`:286, field `status`:293, field `cause`:294, field `url`:295, field `details`:296, field `trace`:297 |
| class `ConnectionException`:301 | ctor `new`:302 |
| class `ConnectionTimeoutException`:313 | ctor `new`:314 |
| class `SendTimeoutException`:325 | ctor `new`:326 |
| class `ReceiveTimeoutException`:337 | ctor `new`:338 |
| class `CertificateException`:349 | ctor `new`:350 |
| class `RequestCancelledException`:361 | ctor `new`:362 |
| class `UnknownNetworkException`:373 | ctor `new`:374 |
| class `BadResponseException`:385 | ctor `new`:386 |
| class `UnauthorizedException`:397 | ctor `new`:398 |
| class `ForbiddenException`:402 | ctor `new`:403 |
| class `NotFoundException`:407 | ctor `new`:408 |
| class `ValidationException`:412 | ctor `new`:413 |
| class `ServerException`:417 | ctor `new`:418 |
| class `TransformTimeoutException`:422 | ctor `new`:423 |

### lib/src/cancellation.dart

lib/netora.dart:7

| Declaration | Explicit exported members |
|---|---|
| class `RequestCancellation`:3 | get `isCancelled`:8, method `cancel`:11, method `subscribe`:33 |

### lib/src/dio_client.dart

lib/netora.dart:8. Hidden `executeTransfer`

| Declaration | Explicit exported members |
|---|---|
| function `createDio`:38 | — |
| class `DioApiClient`:61 | ctor `new`:62, field `headersProvider`:144, field `onAvailabilityFailure`:148 **+**, field `onAvailabilityIssue`:149, get `cache`:161, method `request`:195, method `close`:489 |

### lib/src/transfer/file_transfer_client.dart

lib/netora.dart:9

| Declaration | Explicit exported members |
|---|---|
| abstract interface class `FileTransferClient`:3 | method `upload`:4, method `download`:5, method `close`:6 |

### lib/src/transfer/dio_file_transfer_client.dart

lib/netora.dart:10

| Declaration | Explicit exported members |
|---|---|
| class `DioFileTransferClient`:22 | ctor `new`:23, ctor `usingClient`:43, field `transferObservability`:53, method `upload`:57, method `download`:246, method `close`:482 |

### lib/src/transfer/transfer_models.dart

lib/netora.dart:11. Hidden `safePartName`, `emitTransfer`

| Declaration | Explicit exported members |
|---|---|
| enum `TransferDirection`:10 | value `upload`:10, value `download`:10 |
| enum `TransferStatus`:12 | value `started`:12, value `active`:12, value `completed`:12, value `failed`:12, value `cancelled`:12 |
| class `TransferProgress`:16 | ctor `new`:17, field `direction`:24, field `status`:25, field `transferredBytes`:26, field `totalBytes`:27, field `attempt`:28, get `percentage`:29 |
| typedef `TransferProgressCallback`:36 | — |
| class `UploadFile`:38 | ctor `new`:39, field `fieldName`:54, field `source`:55, field `filename`:56, field `contentType`:56, method `toString`:58 |
| class `UploadRequest`:73 | ctor `new`:74, field `path`:96, field `files`:97, field `fields`:98, field `multipart`:99, field `allowReplay`:99, field `method`:100, field `config`:101, field `onProgress`:102, method `toString`:104 |
| enum `RangeIgnoredPolicy`:107 | value `fail`:107, value `restart`:107 |
| class `DownloadResume`:109 | ctor `new`:110, field `offset`:138, field `etag`:139, field `lastModified`:139, field `lastModifiedIsStrong`:142, field `expectedTotal`:143, field `allowUnvalidated`:144, field `rangeIgnored`:145, method `toString`:147 |
| class `DownloadIntegrityContext`:150 | ctor `new`:151, field `length`:152, field `openRead`:153 |
| class `DownloadRequest`:156 | ctor `new`:157, field `path`:178, field `destination`:179, field `config`:180, field `resume`:181, field `expectedSize`:182, field `validateIntegrity`:183, field `overwrite`:184, field `partialPolicy`:185, field `onProgress`:186, method `toString`:188 |
| class `UploadResult`:191 | ctor `new`:192, field `response`:197, field `bytesRead`:198, field `transferId`:199 |
| class `DownloadResult`:202 | ctor `new`:203, field `bytesWritten`:213, field `totalSize`:213, field `statusCode`:214, field `resumed`:215, field `headers`:216, field `transferId`:217 |
| class `TransferEvent`:222 | ctor `new`:223, field `transferId`:234, field `direction`:235, field `status`:236, field `bytesAttempted`:237, field `committedBytes`:237, field `attempts`:237, field `duration`:238, field `statusCode`:239, field `resumed`:240, method `toDiagnostics`:241, method `toString`:253 |
| class `TransferObservabilityConfig`:256 | ctor `new`:257, field `enableLogging`:263, field `enableMetrics`:263, field `logger`:264, field `metricsObserver`:264 |

### lib/src/transfer/transfer_source.dart

lib/netora.dart:12

| Declaration | Explicit exported members |
|---|---|
| abstract class `TransferSource`:4 | ctor `new`:5, ctor `fromBytes`:6, ctor `fromPath`:11, ctor `fromReader`:17, ctor `fromStream`:24, get `replayable`:35, get `filename`:36, get `contentType`:37, method `contentLength`:38, method `openRead`:39, method `toString`:41 |
| class `BytesTransferSource`:44 | ctor `new`:45, field `filename`:53, field `contentType`:55, get `replayable`:57, method `contentLength`:59, method `openRead`:61 |
| class `ReaderTransferSource`:64 | ctor `new`:65, field `reader`:76, field `length`:77, field `replayable`:80, field `filename`:82, field `contentType`:84, method `contentLength`:86, method `openRead`:88 |
| class `PathTransferSource`:97 | ctor `new`:98, field `path`:108, field `filename`:110, field `contentType`:112, field `replayable`:114, method `contentLength`:116, method `openRead`:118 |

### lib/src/transfer/transfer_destination.dart

lib/netora.dart:13

| Declaration | Explicit exported members |
|---|---|
| abstract class `TransferDestination`:9 | ctor `new`:10, ctor `fromPath`:11, ctor `fromWriter`:13, ctor `fromSink`:17, method `begin`:19, method `toString`:25 |
| class `MemoryTransferDestination`:43 | ctor `new`:44, field `maxBytes`:52, get `bytes`:56, get `partialBytes`:57, method `begin`:59 |
| class `WriterTransferDestination`:114 | ctor `new`:115, field `write`:116, field `flush`:117, method `begin`:119 |
| class `SinkTransferDestination`:149 | ctor `new`:150 |

### lib/src/transfer/transfer_errors.dart

lib/netora.dart:14. Hidden `transferIo`

| Declaration | Explicit exported members |
|---|---|
| enum `TransferFailure`:3 | value `source`:4, value `destination`:5, value `unsupportedSource`:6, value `resume`:7, value `integrity`:8 |
| class `TransferException`:12 | ctor `new`:13, field `failure`:15, method `toDiagnostics`:17 |
| class `TransferCleanupException`:24 | ctor `new`:25, field `primaryFailure`:38, field `cleanupFailures`:39 |

### lib/src/auth/contracts.dart

lib/netora.dart:15

| Declaration | Explicit exported members |
|---|---|
| class `TokenPair`:6 | ctor `new`:7, field `accessToken`:19, field `refreshToken`:20, field `accessTokenExpiresAt`:21, field `refreshTokenExpiresAt`:22, method `accessExpired`:23, method `refreshExpired`:25, method `toString`:28, method `toDiagnostics`:29 |
| abstract interface class `TokenProvider`:37 | method `readTokens`:38, method `saveTokens`:39, method `clearTokens`:40 |
| abstract interface class `TokenRefreshHandler`:45 | method `refresh`:46 |
| enum `AuthMode`:49 | value `required`:49, value `optional`:49, value `none`:49 |
| const `authRequestSettingsKey`:52 | — |
| class `AuthRequestSettings`:55 | ctor `new`:56, field `mode`:62, field `allowRefresh`:63, field `allowReplay`:64, field `overwriteAuthorization`:65 |
| class `AuthRequestContext`:69 | ctor `new`:70, field `uri`:77, field `method`:78, field `headers`:79, field `metadata`:80, field `body`:81, method `toString`:83 |
| abstract class `AuthRequestPolicy`:87 | ctor `new`:88, method `settingsFor`:89, method `mayAttachCredentials`:92, method `mayReplay`:103 |
| class `DefaultAuthRequestPolicy`:108 | ctor `new`:109 |
| enum `SessionEndReason`:112 | value `refreshRejected`:113, value `missingRefreshToken`:114, value `invalidCredentials`:115, value `logout`:116 |
| abstract interface class `SessionHandler`:120 | method `onSessionEnded`:121 |
| abstract class `AuthFailurePolicy`:126 | ctor `new`:127, method `expirationReason`:128 |
| class `DefaultAuthFailurePolicy`:134 | ctor `new`:135, field `expireWithoutRefreshToken`:136, method `expirationReason`:138 |
| class `AuthenticationException`:155 | ctor `new`:156 |
| class `AuthenticationRequiredException`:159 | ctor `new`:160 |
| class `AuthenticationDestinationException`:163 | ctor `new`:164 |
| class `SessionChangedException`:168 | ctor `new`:169 |
| class `MissingRefreshTokenException`:172 | ctor `new`:173 |
| class `RefreshRejectedException`:177 | ctor `new`:178 |
| class `TokenStorageException`:182 | ctor `new`:183 |
| class `TokenRefreshException`:187 | ctor `new`:188 |
| class `SessionNotificationException`:192 | ctor `new`:193 |

### lib/src/auth/session.dart

lib/netora.dart:16. Hidden `isRefreshOperation`

| Declaration | Explicit exported members |
|---|---|
| class `SessionSnapshot`:15 | ctor `new`:16, field `generation`:17, field `tokens`:18, method `toString`:20 |
| class `AuthSession`:25 | ctor `new`:26, field `tokenProvider`:27, field `sessionHandler`:28, get `generation`:33, method `watchGeneration`:37, method `checkGeneration`:90, method `read`:94, method `replaceTokens`:106, method `logout`:120, method `expire`:122, method `commitRefresh`:154 |
| class `RefreshCoordinator`:179 | ctor `new`:180, field `session`:186, field `refreshHandler`:187, field `failurePolicy`:188, field `clock`:189, method `refresh`:195 |

### lib/src/reliability/retry.dart

lib/netora.dart:17

| Declaration | Explicit exported members |
|---|---|
| enum `RetryFailureKind`:7 | value `http`:8, value `connection`:9, value `connectionTimeout`:10, value `sendTimeout`:11, value `receiveTimeout`:12, value `transformTimeout`:13 |
| enum `RetryJitter`:16 | value `none`:16, value `full`:16 |
| const `retryRequestSettingsKey`:18 | — |
| const `maxSafeDelayMicroseconds`:19 | — |
| class `RetryRequestSettings`:22 | ctor `new`:23, field `config`:24, field `allowReplay`:25 |
| class `RetryContext`:29 | ctor `new`:30, field `method`:37, field `failure`:38, field `retries`:39, field `statusCode`:40, field `allowReplay`:41 |
| abstract interface class `RetryPolicy`:44 | method `shouldRetry`:45 |
| class `DefaultRetryPolicy`:49 | ctor `new`:50, method `shouldRetry`:52 |
| class `RetryConfig`:58 | ctor `new`:59, field `enabled`:97, field `maxRetries`:98, field `initialDelay`:99, field `maxDelay`:100, field `multiplier`:101, field `jitter`:102, field `retryableStatuses`:103, field `retryableFailures`:106, field `respectRetryAfter`:107, field `maxTotalRetryDuration`:111, field `policy`:112, field `scheduler`:113, field `random`:114, field `utcNow`:115 |
| class `ExponentialBackoff`:119 | ctor `new`:120, method `delay`:121 |
| abstract interface class `RetryScheduler`:148 | method `wait`:149 |
| class `TimerRetryScheduler`:152 | ctor `new`:153, method `wait`:155 |

### lib/src/reliability/retry_after.dart

lib/netora.dart:18

| Declaration | Explicit exported members |
|---|---|
| class `RetryAfterParser`:5 | ctor `new`:6, method `parseDate`:9, method `parse`:16 |

### lib/src/observability/events.dart

lib/netora.dart:19. Hidden `deliverSafe`

| Declaration | Explicit exported members |
|---|---|
| function `generateCorrelationId`:5 | — |
| enum `NetworkLogKind`:13 | value `requestStarted`:14, value `responseReceived`:15, value `requestFailed`:16, value `retryScheduled`:17, value `retryAttempted`:18, value `retryExhausted`:19, value `requestCancelled`:20, value `requestCompleted`:21 |
| enum `NetworkOutcome`:24 | value `success`:24, value `failure`:24, value `cancelled`:24 |
| enum `NetworkMetricKind`:26 | value `attemptCompleted`:26, value `requestCompleted`:26 |
| enum `NetworkFailureCategory`:28 | value `http`:29, value `connection`:30, value `timeout`:31, value `certificate`:32, value `authentication`:33, value `programming`:34, value `cancelled`:35, value `unknown`:36 |
| class `NetworkLogEvent`:41 | ctor `new`:42, field `kind`:53, field `requestId`:54, field `method`:55, field `attempts`:56, field `retries`:57, field `statusCode`:58, field `duration`:59, field `delay`:60, field `failure`:61, method `toDiagnostics`:62, method `toString`:74 |
| class `NetworkMetrics`:79 | ctor `new`:80, field `kind`:91, field `requestId`:92, get `logicalRequestCount`:93, field `attemptCount`:95, field `retryCount`:96, field `outcome`:97, field `statusCode`:98, field `totalDuration`:99, field `attemptDuration`:100, field `retryWaitingDuration`:101, method `toDiagnostics`:102, method `toString`:115 |
| class `CorrelationConfig`:120 | ctor `new`:121, field `headerName`:151, field `overwriteExisting`:152, field `trustedOrigins`:153, field `generator`:154, field `redirectControlSupported`:155 |
| class `ObservabilityConfig`:160 | ctor `new`:161, field `enableLogging`:168, field `enableMetrics`:169, field `logger`:170, field `metricsObserver`:171, field `correlation`:172 |

### lib/src/timing.dart

lib/netora.dart:20. Hidden `elapsedSince`

| Declaration | Explicit exported members |
|---|---|
| abstract interface class `MonotonicClock`:2 | get `elapsed`:3 |
| class `StopwatchClock`:7 | ctor `new`:8, get `elapsed`:11 |

### lib/src/auth/interceptor.dart

lib/netora.dart:21. Hidden `cacheAuthenticationDestinationAllowed`

| Declaration | Explicit exported members |
|---|---|
| class `AuthenticationConfig`:22 | ctor `new`:23, field `session`:61, field `trustedOrigins`:62, field `requestPolicy`:63, field `authorizationScheme`:64, field `allowInsecureHttp`:65, field `redirectControlSupported`:69, field `clock`:70, field `coordinator`:71 |
| class `AuthInterceptor`:107 | ctor `new`:108, field `dio`:112, field `authentication`:113, method `retainForClient`:122, method `prepareMetadata`:144, method `isSessionBound`:154, method `onRequest`:231, method `onResponse`:341, method `onError`:350 |

### lib/src/cache/cache_config.dart

lib/netora.dart:22

| Declaration | Explicit exported members |
|---|---|
| enum `CachePolicy`:8 | value `networkOnly`:9, value `cacheOnly`:10, value `cacheFirst`:11, value `networkFirst`:12, value `refresh`:13, value `noStore`:14 |
| enum `CacheSource`:17 | value `network`:17, value `cache`:17, value `revalidated`:17, value `offline`:17 |
| enum `CacheEventKind`:19 | value `hit`:20, value `miss`:21, value `write`:22, value `expiration`:23, value `revalidation`:24, value `invalidation`:25, value `offlineFallback`:26, value `storageFailure`:27 |
| const `cacheRequestSettingsKey`:30 | — |
| class `CacheRequestSettings`:32 | ctor `new`:33, field `policy`:41, field `ttl`:42, field `offlineFallback`:43, field `allowStale`:43 |
| class `CacheEvent`:47 | ctor `new`:48, field `kind`:49, field `duration`:50, field `statusCode`:51, method `toDiagnostics`:52, method `toString`:58 |
| class `CacheObservabilityConfig`:61 | ctor `new`:62, field `enableLogging`:68, field `enableMetrics`:68, field `logger`:69, field `metricsObserver`:69, method `emit`:70 |
| abstract class `CacheEligibilityPolicy`:77 | ctor `new`:78, method `allowsRequest`:79, method `allowsResponse`:80 |
| class `DefaultCacheEligibilityPolicy`:83 | ctor `new`:84 |
| class `CacheConfig`:87 | ctor `new`:88, field `enabled`:120, field `offlineFallback`:120, field `allowStale`:120, field `failOnStorageError`:120, field `redirectControlSupported`:120, field `policy`:125, field `defaultTtl`:126, field `maxStale`:126, field `maxEntries`:127, field `maxBytes`:127, field `maxEntryBytes`:127, field `store`:128, field `keyStrategy`:129, field `scopeStrategy`:130, field `eligibility`:131, field `observability`:132, field `clock`:133 |
| class `CacheResponseInfo`:136 | ctor `new`:137, field `source`:144, field `isStale`:145, field `entryKey`:148, field `resourceKey`:148, field `scope`:148, get `fromCache`:149, method `toString`:151 |
| class `CacheMissException`:154 | ctor `new`:155 |
| class `CacheValidationException`:158 | ctor `new`:159 |
| class `CacheStorageException`:162 | ctor `new`:163 |

### lib/src/cache/cache_key.dart

lib/netora.dart:23

| Declaration | Explicit exported members |
|---|---|
| class `CacheKeyContext`:8 | ctor `new`:9, field `method`:16, field `scope`:16, field `representation`:16, field `uri`:17, field `headers`:18, method `toString`:20 |
| abstract interface class `CacheKeyStrategy`:25 | method `keyFor`:26 |
| class `HmacCacheKeyStrategy`:31 | ctor `new`:32, method `protectScope`:43, method `keyFor`:45, method `toString`:63 |
| class `CacheScopeContext`:66 | ctor `new`:67, field `sessionIdentity`:72, field `generation`:73, field `authenticated`:74, method `toString`:76 |
| abstract interface class `CacheScopeStrategy`:79 | method `scopeFor`:80 |
| class `SessionCacheScopeStrategy`:84 | method `scopeFor`:88 |
| class `PersistentCacheScopeStrategy`:99 | ctor `new`:100, field `identifier`:101, method `scopeFor`:103 |

### lib/src/cache/cache_entry.dart

lib/netora.dart:24. Hidden `cacheHeaderNames`

| Declaration | Explicit exported members |
|---|---|
| enum `CachePayloadType`:7 | value `json`:7, value `text`:7, value `bytes`:7, value `empty`:7 |
| class `CacheEntry`:10 | ctor `new`:11, field `version`:62, field `statusCode`:62, field `key`:63, field `resourceKey`:63, field `scope`:63, field `payload`:63, field `validationId`:64, field `initialAge`:65, field `payloadType`:66, field `headers`:67, field `storedAt`:68, field `freshUntil`:68, field `noCache`:69, field `mustRevalidate`:69, field `vary`:70, method `isFresh`:71, method `decodePayload`:73, get `sizeBytes`:79, method `toJson`:80, ctor `fromJson`:97, method `toString`:117 |

### lib/src/cache/cache_store.dart

lib/netora.dart:25

| Declaration | Explicit exported members |
|---|---|
| abstract interface class `CacheStore`:12 | method `revision`:13, method `read`:14, method `write`:15, method `delete`:21, method `invalidateResource`:22, method `invalidateScope`:23, method `clear`:24, method `pruneExpired`:25 |

### lib/src/cache/memory_cache_store.dart

lib/netora.dart:26

| Declaration | Explicit exported members |
|---|---|
| class `MemoryCacheStore`:6 | ctor `new`:7, field `maxEntries`:12, field `maxBytes`:12, get `length`:15, get `bytesUsed`:16, method `revision`:18, method `read`:20, method `write`:27, method `delete`:62, method `invalidateResource`:68, method `invalidateScope`:71, method `clear`:74, method `pruneExpired`:81 |

### lib/src/cache/cache_control.dart

lib/netora.dart:27. Hidden `cacheHttpDate`, `cacheFreshness`

| Declaration | Explicit exported members |
|---|---|
| class `CacheControl`:4 | ctor `parse`:6, field `directives`:73, field `invalid`:74, get `noStore`:75, get `noCache`:76, get `mustRevalidate`:77, get `maxAge`:78, get `unsupported`:79, method `seconds`:98 |

### lib/src/cache/cache_controller.dart

lib/netora.dart:28

| Declaration | Explicit exported members |
|---|---|
| class `CacheController`:6 | ctor `new`:7, field `store`:8, method `invalidateEntry`:20, method `invalidateResource`:22, method `invalidateScope`:24, method `clear`:26, method `pruneExpired`:27 |

### lib/src/transfer/write_session.dart

Via transfer_destination.dart:7, only PartialDownloadPolicy and TransferWriteSession.

| Declaration | Explicit exported members |
|---|---|
| enum `PartialDownloadPolicy`:1 | value `delete`:1, value `preserve`:1 |
| abstract interface class `TransferWriteSession`:5 | method `write`:6, method `openRead`:7, method `commit`:8, method `abort`:9 |

### Transport boundary

Direct Dio surface includes createDio and DioApiClient (dio_client.dart:38,61–76), DioFileTransferClient and usingClient (transfer/dio_file_transfer_client.dart:22–50), DioErrorMapper.map (errors.dart:201–206), AuthInterceptor inheritance, constructor, dio and onRequest/onResponse/onError (auth/interceptor.dart:107–112,231,341,350). Even transport-neutral signatures can have Dio-dependent implementations such as auth/contracts.dart:142 and auth/session.dart:254. ApiClient, NetworkResponse, settings, cancellation, retry policy, timing, event models, cache storage and transfer contracts can be used without naming Dio. The package still requires Dio. Public AuthInterceptor.retainForClient at :122, session snapshot/refresh coordination and CacheControl expose implementation choices. Hiding them later can break consumers. Internal src imports are outside this barrel contract.

## 15. Dependencies

The following versions reflect the locked run. Latest means the observed pub outdated result. A dash means no newer version listed, without an independent registry check. SDK and license evidence comes from each installed package's pubspec.yaml and LICENSE. Platform notes are scoped to this project.

| Package and manifest line | Constraint → installed → newer | Purpose and necessity | SDK, platform and concern | License |
|---|---|---|---|---|
| dio:8 | ^5.11.1 → 5.11.1 → — | Required by client, auth, errors, replay, observability, retry, cache and transfer | >=2.18.0 <4, native and browser adapters differ, public coupling | MIT |
| crypto:9 | ^3.0.7 → 3.0.7 → 3.0.8 | Required by cache/cache_key.dart:4,31 for HMAC | ^3.4.0, portable, key lifecycle belongs in review | BSD-3-Clause |
| test:11 | ^1.26.0 → 1.31.1 → 1.34.0 | Required by both suites | ^3.10.0, VM and browser runner, current suite uses IO | BSD-3-Clause |
| lints:12 | ^6.0.0 → 6.1.0 → — | Required by analysis_options.yaml:1 | ^3.8.0, development only, rules can drift | BSD-3-Clause |

No obviously unused or duplicate direct dependencies. Caret bounds permit compatible updates within each major, with no demonstrated overconstraint or unsafe widening. The project SDK floor exceeds the declared minima of all four. Earlier SDK compatibility and minimum-version resolution are untested. Pub get reported 17 newer versions and outdated classified 17 locked dependencies as upgradable. No advisory database audit or vulnerability clearance. No upgrade performed.

### Complete transitive resolution

Traverse .dart_tool/package_graph.json dependencies from dio and crypto for runtime reachability. Subtract the root and four manifest entries. Each row gives the locked version and immediate parents. Dev means reachable only through development dependencies.

| Transitive package | Version | Scope | Parents |
|---|---|---|---|
| _fe_analyzer_shared | 96.0.0 | Dev | analyzer |
| analyzer | 10.2.0 | Dev | test, test_core |
| args | 2.7.0 | Dev | cli_config, coverage, test_core |
| async | 2.13.1 | Runtime | dio, frontend_server_client, glob, http_multi_server, matcher, pool, shelf, stream_channel, test, test_api, test_core, watcher, web_socket_channel |
| boolean_selector | 2.1.2 | Dev | test, test_api, test_core |
| cli_config | 0.2.0 | Dev | coverage |
| collection | 1.19.1 | Runtime | analyzer, async, dio, glob, http_parser, pub_semver, shelf, source_span, test, test_api, test_core, typed_data, yaml |
| convert | 3.1.2 | Dev | analyzer, shelf_static |
| coverage | 1.15.1 | Dev | test, test_core |
| dio_web_adapter | 2.2.2 | Runtime | dio |
| file | 7.0.1 | Dev | glob |
| frontend_server_client | 4.0.0 | Dev | test_core |
| glob | 2.2.0 | Dev | analyzer, coverage, test_core |
| http_multi_server | 3.2.2 | Dev | test |
| http_parser | 4.1.2 | Runtime | dio, dio_web_adapter, shelf, shelf_static |
| io | 1.1.0 | Dev | test, test_core |
| logging | 1.3.0 | Dev | coverage, webkit_inspection_protocol |
| matcher | 0.12.20 | Dev | test |
| meta | 1.19.0 | Runtime | _fe_analyzer_shared, analyzer, async, coverage, dio, dio_web_adapter, file, io, matcher, test_api, test_core |
| mime | 2.1.0 | Runtime | dio, shelf_static |
| node_preamble | 2.0.2 | Dev | test |
| package_config | 2.2.0 | Dev | analyzer, coverage, test, test_core |
| path | 1.9.1 | Runtime | analyzer, coverage, dio, file, frontend_server_client, glob, io, package_config, shelf, shelf_packages_handler, shelf_static, source_map_stack_trace, source_span, stack_trace, test, test_core, watcher |
| pool | 1.5.3 | Dev | test, test_core |
| pub_semver | 2.2.1 | Dev | analyzer |
| shelf | 1.4.2 | Dev | shelf_packages_handler, shelf_static, shelf_web_socket, test |
| shelf_packages_handler | 3.0.2 | Dev | test |
| shelf_static | 1.1.3 | Dev | shelf_packages_handler, test |
| shelf_web_socket | 3.0.0 | Dev | test |
| source_map_stack_trace | 2.1.2 | Dev | test_core |
| source_maps | 0.10.13 | Dev | coverage, source_map_stack_trace, test_core |
| source_span | 1.10.2 | Runtime | _fe_analyzer_shared, analyzer, boolean_selector, http_parser, source_maps, string_scanner, test, test_api, test_core, yaml |
| stack_trace | 1.12.2 | Dev | coverage, matcher, pool, shelf, source_map_stack_trace, test, test_api, test_core |
| stream_channel | 2.1.4 | Dev | shelf, shelf_web_socket, test, test_api, test_core, web_socket_channel |
| string_scanner | 1.4.1 | Runtime | boolean_selector, glob, http_parser, io, test_api, yaml |
| term_glyph | 1.2.2 | Runtime | matcher, source_span, test_api |
| test_api | 0.7.12 | Dev | matcher, test, test_core |
| test_core | 0.6.18 | Dev | test |
| typed_data | 1.4.0 | Runtime | convert, crypto, http_parser, test |
| vm_service | 15.3.0 | Dev | coverage, test_core |
| watcher | 1.2.1 | Dev | analyzer |
| web | 1.1.1 | Runtime | dio_web_adapter, web_socket, web_socket_channel |
| web_socket | 1.0.1 | Dev | web_socket_channel |
| web_socket_channel | 3.0.3 | Dev | shelf_web_socket, test |
| webkit_inspection_protocol | 1.2.1 | Dev | test |
| yaml | 3.1.4 | Dev | analyzer, cli_config, coverage, test, test_core |

## 16. Repository hygiene

.gitignore:1–4 covers .dart_tool (6 local files), build (14 including JS bundles, maps, snapshots and Flutter assets), coverage and lock. These are local artifacts, with no tracked caches or IDE configuration. desktop.ini is outside the ignore list. Generated package config contains machine-specific paths. No absolute host paths in tracked source detected. tool/cache_xhr_audit.dart:7,86 uses IPv4 loopback and an ephemeral port. Tests use reserved fixture hosts at request_options_test.dart:13,62. Examples use demonstration hosts.

Case-insensitive searches of working-tree paths and text for previous identities, URLs, credential labels, bearer literals, common key prefixes, JWT-like strings, private-key markers and machine paths were combined with inspection of fixtures. **0 confirmed exposed secrets**. Authentication example lines 9–15 and 53–74 use demonstration credentials and memory storage. No private service endpoint, customer workflow or production branding confirmed. One test prefix matches a client brand (N05). Git history, binary contents, external systems and credential validity were not examined. This heuristic result cannot establish absence of secrets. Keep this report local until workstation details are reviewed.

README.md:1000,1235–1236 references absent PHASE4_AUDIT.md, PHASE5_REPORT.md and PHASE5_AUDIT.md. README.md:250–252 describes an adapter fixture while the current suite resolves through an interceptor. The local path install at :21–26 works only with the assumed sibling checkout. No duplicate tracked guides. External RFC anchors were not tested.

## 17. Platform compatibility

Evidence is limited to this run. Dio 5.11.1 lib/src/adapter.dart:6–8 selects an IO or browser adapter. Netora transfer_source.dart:1 and transfer_destination.dart:3 conditionally import platform_io.dart (dart:io at :1) or platform_stub.dart:4–9. test/transport_lifecycle_test.dart:2 and tool/cache_xhr_audit.dart:3 require IO. No Flutter SDK dependency.

| Target | Evidence | Required next verification |
|---|---|---|
| Windows | VM suite passed including real local file operations, no standalone native build | Real adapter, concurrency, file replacement and permissions |
| Android | Inferred IO route only | Device TLS, sandbox storage, cancellation and app lifecycle |
| iOS | Inferred IO route only | Device transport policy, sandbox paths and suspension |
| macOS | Inferred IO route only | Networking entitlements, file locks and rename semantics |
| Linux | Inferred IO route only | Permissions, case-sensitive paths and atomic publication |
| Web | JS compilation verified for caching and file_transfer examples only | Chrome runtime, redirects, preflight, exposed headers, streaming and memory limits |
| Dart Server | Windows VM subset exercised, server deployment unverified | Long-lived pools, shutdown, concurrent refresh and sustained transfer load |

Browser paths fail via the stub. Prefer portable streams and destinations subject to adapter buffering. AuthenticationConfig at auth/interceptor.dart:30–32,67–68 and CacheConfig at cache/cache_config.dart:103–105 gate redirect control for JS. README.md:1219–1229 describes default cache bypass and authentication rejection. Cross-origin conditional requests need server CORS support and readable validation headers. Browser-managed cache behavior is separate. See [MDN CORS guide](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/CORS). No browser runtime, Flutter app, Wasm, native AOT or live network validation.

## 18. Netora rename migration checklist

The supplied legacy identity differs from HEAD. Before this report there were zero case-insensitive matches for `reusable_network`, its hyphenated or camel-case forms in working-tree text or paths, including ignored text outside .git. Binary caches and history are outside the search. No rename performed.

- [x] Verify directory and remote basename, pubspec.yaml:1, lib/netora.dart:2–28 (unnamed library), README.md:1,25,30,496 and package imports in all examples and tests. No stale identifier found in scripts or configuration.
- [ ] Confirm intended GitHub owner, repository visibility, package availability and publishing rights separately. No registry name claim.
- [ ] Check downstream manifests, overrides, old entry point imports, deep src imports, CI, badges, generated docs, snippets, external links and issues. Migrate to `package:netora/netora.dart` where supported.
- [ ] Decide whether legacy consumers need a compatibility package or migration window. Multiple package identities can break type identity, imports and dependency resolution. Document API and SDK changes before 1.0.
- [ ] Review remaining brand-like test prefix, description, slogan and ownership. Regenerate consumer package maps and validate examples and supported platform matrix after approval. Keep publication disabled until separate sign-off.

## 19. Open-source readiness

README provides an extensive feature tour and local installation. README.md:203–234 gives an architecture sketch. Five examples exist. No standalone architecture guide, migration guide, release guide, LICENSE, CHANGELOG.md, CONTRIBUTING.md, CODE_OF_CONDUCT.md, SECURITY.md, GitHub Actions, issue or PR templates, or dependency-update automation. No repository, homepage, issue tracker or documentation URL in pubspec.yaml:1–12. No independent proof of rights in the supplied tree. README.md:16–17 explicitly leaves licensing undecided. Consult [Dart publication guidance](https://dart.dev/tools/pub/publishing) after rights review. No license selection, publication dry run or registry submission.

## 20. Known limitations

One Windows host, one SDK, one locked graph, one VM run. No dependency upgrade, vulnerability clearance, load test, live API, rights determination or historical recovery. Browser harness unavailable as delivered. Code structure and hit counts cannot establish correctness or prove a security defect. API inventory is declaration-based, not a resolved signature compatibility diff. Analyzer counters exclude synthetic APIs. Reproducing exact dependency versions needs the ignored lock or equivalent archival inputs. Version notices are time-sensitive.

## 21. Baseline metrics

| Metric | Current baseline | Target | Status |
|---|---|---|---|
| Production Dart files | 40 | N/A | Counted |
| Production lines of code | 5,806 | N/A | Counted |
| Test files | 2 | N/A | Counted |
| Total tests | 7 | N/A | All passed |
| Failed tests | 0 | 0 | Met |
| Skipped tests | 0 | Justified only | None |
| Line coverage | 456/2,783 = 16.39% | ≥90% | Below |
| Analyzer errors | 0 | 0 | Met |
| Analyzer warnings | 0 | 0 | Met |
| Analyzer infos | 0 | 0 | Met |
| Unformatted files | 0 | 0 | Met |
| Public API documentation | 3/759 = 0.40% | 100% | Below |
| Dependency count | 2 runtime + 2 dev + 46 transitive | Justified | Direct uses found |
| Confirmed exposed secrets | 0 | 0 | None confirmed in scan |

## 22. Prioritized findings

Severity reflects release impact. No confirmed Critical finding. Missing artifacts are anchored to the corresponding existing declaration or instruction.

| ID | Severity | Evidence status | Title | Module and location | Description and evidence | Potential impact | Next step |
|---|---|---|---|---|---|---|---|
| N01 | High | Confirmed | Distribution rights unresolved | Release · README.md:16–17, pubspec.yaml:4 | No LICENSE or documented grant, publication disabled | Redistribution rights uncertain | Confirm provenance and permission with rights holders before selecting terms |
| N02 | High | Confirmed | Critical paths lack execution evidence | Auth, transfers, cache · lib/src/auth/interceptor.dart:107, lib/src/transfer/dio_file_transfer_client.dart:57,246, lib/src/cache/cache_runtime.dart:208 | 0/203 and 0/278 in first two files, only 14/456 in cache runtime | Regressions could pass the entire suite | Prioritize session races, cross-scope reads, retry budgets and range validation in a future test plan |
| N03 | High | Confirmed | Browser validation cannot be repeated | Web · tool/cache_xhr_audit.dart:81, README.md:1222–1225 | Chrome target test/cache_xhr_browser_test.dart absent despite five described cases | No repeatable XHR evidence | Locate authoritative test sources and revalidate CORS, redirects and cancellation |
| N04 | Medium | Confirmed | Public documentation gap | API · lib/src/client.dart:29–51, lib/netora.dart:4–28 | 756 of 759 declarations lack direct Dart docs | Consumers may miss lifecycle or error semantics | Define documented contract and inheritance policy before enforcing coverage |
| N05 | Medium | Confirmed string, ownership unverified | Legacy branding in test | Tests · test/transport_lifecycle_test.dart:69 | Temporary directory prefix matches supplied former client name | Identity remains in distributed test sources | Review provenance and plan neutral naming |
| N06 | Medium | Potential | Stable surface includes infrastructure | Transport · lib/src/auth/interceptor.dart:107–122, lib/src/dio_client.dart:38–76, lib/src/errors.dart:206 | Interceptor leases and Dio types are directly exposed | Changing adapters may break integrations | Classify deliberate extension points and document compatibility boundary |
| N07 | Medium | Confirmed | Validation documentation diverges | Docs · README.md:250–252,996–1000,1235–1236, test/request_options_test.dart:17–30 | Three missing audit links and different fixture design | Historical claims cannot be reconstructed | Reconcile evidence and distinguish historical runs |
| N08 | Medium | Potential | Browser capabilities differ | Web · lib/src/auth/interceptor.dart:67–68, lib/src/transfer/platform_stub.dart:4–9, README.md:993–995,1219–1229 | Redirect, native path and buffering limitations | Portable compilation may be mistaken for runtime guarantees | Define adapter capability matrix and memory checks |
| N09 | Medium | Confirmed | Release and contribution process absent | Repository · pubspec.yaml:1–12, README.md:19–26,236–248 | Local installation only, no CI, release metadata or community files listed in §19 | No automated regression checks or reporting channel | Agree on minimum governance and reproducible release gates |
| N10 | Low | Potential | Validation environment drift | Toolchain · README.md:15, .gitignore:4, pubspec.yaml:6–12 | 3.13.1 vs documented 3.13.5, ignored lock and 17 upgradable packages | Different graphs on fresh checkout | Archive run inputs and plan minimum and latest SDK checks |
| N11 | Low | Confirmed | Local shell metadata visible | Repository · .gitignore:1–4, desktop.ini:1 | Untracked shell file outside ignore rules | Accidental inclusion | Review local exclusion preference |
| N12 | Informational | Confirmed | Rename premise differs from checkout | Identity · pubspec.yaml:1, lib/netora.dart:2, README.md:30 | Current package and entry point already use target name | Repeating migration could cause needless churn | Limit follow-up to downstream verification per §18 |

## 23. Recommendations for Phase 1.2 — Architecture Audit

1. Trace one logical request through DioApiClient._request, cache lookup, authentication replay, general retry and terminal observation. Identify who owns cancellation and final error reporting at every transition.
2. Model session generation changes alongside cache revision checks and replay eligibility. Review logout during refresh, invalidation while offline and shared client disposal.
3. Map stream ownership from adapter to gate, destination, validator and commit. Review failure cleanup and resumed 200, 206 and 416 handling.
4. Classify each exported type as core contract, optional policy or transport integration. Record what a second transport would have to implement and which changes would break users.
5. Produce a risk-ranked validation plan against this baseline, with separate VM, browser and native evidence. Keep licensing and provenance as independent release decisions.

Phase 1.1 ends here. No remediation or architecture change was applied.
