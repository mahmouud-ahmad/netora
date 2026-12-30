# Netora · Phase 1.3 Reliability, concurrency and resource management

Revision `e89e540b3028dec597a3d1f75596ada6778f24d6` · netora 0.5.0 · Windows x64 · Dart 3.13.1 · Dio 5.11.1

## 1. Release assessment

**Resolve backup retention and concurrent cache deletion before relying on overwrite recovery or concurrent revalidation in production.** Both risks from [Phase 1.2](02_architecture_audit.md) survive a closer review of the failure paths. A separate cache issue affects shutdown. In-flight operations on borrowed transports can still delete entries after the cache closes, even though normal writes are blocked.

Three shuffled runs of the existing suite passed. The file transfer example completed an in-memory resume and handled cancellation. The caching example demonstrated sequential validation, offline delivery and invalidation. None exercised a failed backup restore or overlapping cache updates. No loss of real files or cache data was observed.

| Priority | Finding | Severity | Evidence |
|---|---|---|---|
| 1 | R13-01 · Rollback and cleanup share the only backup | High | Source and bounded model |
| 2 | R13-02 · Key-only deletion can remove a successor | High | Source and bounded model |
| 3 | R13-03 · Cache deletion can outlive close | Medium | Confirmed missing guard, conditional effect |
| 4 | R13-04 · Integrity rejection can preserve suspect bytes | Medium | Confirmed policy behavior, conditional effect |
| 5 | R13-05 · Memory session can publish after termination | Medium | Confirmed missing state check, requires direct session misuse |
| 6 | R13-06 · Per-chunk cancellation subscriptions can accumulate | Medium | Source-based resource risk, unprofiled |
| 7 | R13-07 · Timing failures can bypass release or obscure completion | Medium | Confirmed ordering, requires a throwing clock |

No critical incident established. Severity is a prioritization judgment. Source evidence describes control flow. Model results describe possible states under the specified assumptions. Runtime observations come only from the unmodified tests and examples.

## 2. Reproduction and limits

Before execution, compared SHA-256 for all 52 tracked inputs and the ignored pubspec.lock with the isolated Phase 1.1 copy. All matched. Used that copy with its resolved packages, outside the working tree. Commands below ran in its root. Elapsed times include SDK startup. Used the installed dart-run-static-analysis workflow, verified recommended lints and all three strict language options in analysis_options.yaml:1–6. No fix workflow.

| Command | Exit | Seconds | Observed |
|---|---:|---:|---|
| `dart analyze --fatal-infos lib test example tool` | 0 | 2.560 | No diagnostics |
| `dart test --reporter expanded --test-randomize-ordering-seed=13` | 0 | 3.337 | +7, all passed |
| `dart test --reporter expanded --test-randomize-ordering-seed=137` | 0 | 1.351 | +7, all passed |
| `dart test --reporter expanded --test-randomize-ordering-seed=1379` | 0 | 1.263 | +7, all passed |
| `dart run example/caching.dart` | 0 | 1.885 | Network → cache → expired miss → revalidated → stale offline → invalidated miss, three adapter attempts |
| `dart run example/file_transfer.dart` | 0 | 1.888 | Three-byte upload, four-byte download and resumed result, slow request cancelled |
| `dart run example/reliability.dart` | 0 | 2.082 | Process exit verified |
| `dart run example/authentication.dart` | 0 | 1.706 | Process exit verified |
| `dart run example/main.dart` | 0 | 1.854 | Process exit verified |

Seven distinct tests, 21 successful executions. Changing test order does not control asynchronous scheduling. Examples use offline adapters and some catch errors, so exit status alone is weak evidence. No new tests or source edits. No real filesystem failures, power loss, cross-process writes, heap profiling, real network, persistent store or browser exercise. The [16.39% baseline](01_project_baseline.md) was not remeasured. Source references below are relative to lib/src unless another root is named.

## 3. Native publication and recovery

### R13-01 · High · Transfer storage · Potential loss after failed recovery

**Evidence.** transfer/platform_io.dart:31–81,108–182 and transfer/dio_file_transfer_client.dart:333–418. Extends A12-01. The recovery copy is inside the directory selected for recursive cleanup. Its survival depends on where the error occurs.

| Failure window | State at failure | Recovery path and remaining risk |
|---|---|---|
| Before staging opens | In-isolate keys reserved | begin attempts temporary cleanup and releases both keys in finally. |
| Writing, length check or validation | Original target still in place | Abort closes the handle, applies partial policy and attempts directory cleanup. See R13-04. |
| Old target moved, staged rename fails | Original exists as staging/backup only | Restore runs. If restore throws, the caller still enters abort with the session unfinished. |
| Staged rename succeeds, activity check fails | New target present and old file backed up | Rollback first deletes the new target, then attempts restore. Failed restore leaves the backup exposed to abort. |
| Cleanup fails after the finished flag is set | New file published, old backup may already be gone | Catch can delete the published file before checking backup existence. Partial recursive cleanup could leave neither file. This depends on filesystem behavior. |
| Commit completes, late cancellation or reader cleanup fails | File may already be visible | Caller can observe failure after publication. README.md:891–897 documents the cancellation limit. Avoid assuming a failed Future means an absent target. |

**Bounded model.** Enumerated eight Boolean combinations in memory. Start after the original moved to backup. Consider a failed publication or a successful publication followed by a failed activity check. In the latter case assume removal of the new file succeeds. For each, allow restore to succeed or fail, and abort cleanup either to remove the backup directory or leave it intact. Use the pre-finished paths only. No filesystem calls were made by the model.

| Restore | Abort directory removal | Original outcome across the two publication paths |
|---|---|---|
| Succeeds | Either | Four states with original restored |
| Fails | Leaves directory intact | Two states with original recoverable in backup |
| Fails | Removes directory | Two states with no modeled copy of original |

These counts describe the selected branches, not likelihood. Restore and cleanup errors may be correlated. The final row requires a failed restore followed by successful removal. A rollback exception can also obscure the first exception inside commit before the outer cleanup wrapper sees it.

**Decision and acceptance condition.** Treat a backup required for recovery separately from disposable staging. Once rollback fails, require a recoverable original and both failure causes. Verify that cleanup cannot remove the last usable copy. Document the point after which cleanup errors leave the published target intact. Exercise only disposable fixtures in a later authorized phase.

### R13-04 · Medium · Resume integrity · Rejected staging can replace a trusted prefix

**Evidence.** transfer/transfer_models.dart:107–145,156–184, transfer/dio_file_transfer_client.dart:343–375,397–409, transfer/platform_io.dart:165–177 and transfer/transfer_destination.dart:104–110.

An opt-in preserve policy applies to both network interruption and rejection by the final validator. After a successful write followed by a false integrity result, abort can promote the entire rejected staging file to the partial path or copy it to memory. On a resumed operation this may replace the earlier good prefix. The default delete policy avoids retaining new failed bytes. README.md:933–978 places resume identity and validation duties on consumers.

**Impact.** A size-matching partial might be offered again as a completed prefix. A 416 response with matching offset and validators can finalize the prefix without new bytes. The validator still runs if supplied. Incorrect publication would require a subsequent request that omits an adequate check or accepts suspect data. No bypass of an active rejecting validator was demonstrated.

**Next decision.** Separate recoverable interruption from known integrity rejection. Define whether rejected bytes should be discarded or quarantined. Verify exact partial contents before and after a failed validator, then retry with a matching 416.

### R13-05 · Medium · Memory destination · Terminal sessions lack a publication guard

**Evidence.** transfer/transfer_destination.dart:59–111 and transfer/write_session.dart:5–10. begin checks the destination's busy flag. abort checks the session's finished flag. Memory write and commit do not check that flag or the current owner. With direct session access, A can abort, B can begin, then A can commit with a successful activity callback. A can overwrite the snapshot and clear B's busy flag. A third begin with overwrite enabled could then succeed.

**Impact and next decision.** The standard download path uses one terminal operation. A custom caller retaining the public session can violate exclusive ownership. Specify terminal behavior for write, read, commit and abort, then verify stale sessions cannot change the active owner's data or lease.

## 4. Cache concurrency and lifecycle

### R13-02 · High · Cache consistency · Conditional writes coexist with unconditional deletion

**Evidence.** cache/cache_runtime.dart:272–301,422–441,470–480,527–565,691–759, cache/cache_store.dart:12–25 and cache/memory_cache_store.dart:26–46,54–79. Extends A12-02.

A normal in-memory write checks the store revision, expected validation ID and a validity callback before replacement. It preserves the revision. Invalidation increments the revision. Internal deletion uses only the key. A non-storable 200 can delete a candidate at :563. A revalidated non-storable representation at :536 also checks revision, which still permits a same-revision replacement. A late payload rejection uses another deletion at :734.

**Interleaving model.** Start with entry E at revision zero. Lowercase a and b each capture the current revision and identity. Uppercase A deletes by key for a non-storable 200 if a captured a candidate. Uppercase B attempts a valid cacheable replacement F using b's revision and identity. Enumerate all permutations preserving a before A and b before B. Treat each step as atomic, assume the same key and scope, and exclude failures, expiry and other actors. The comparison column changes only A to require the captured revision and identity. It is an alternative model, not an implemented change.

| Order | Current final entry | With conditional deletion | Interpretation |
|---|---|---|---|
| aAbB | F | F | B observes the deletion and writes a new entry |
| abAB | Empty | Empty | A advances revision, B's old write fails |
| abBA | Empty | F | A deletes B's successor |
| baAB | Empty | Empty | Same revision fence as abAB |
| baBA | Empty | F | A deletes B's successor |
| bBaA | Empty | Empty | A actually observed F |

**Impact.** Two of six abstract schedules lose a replacement that A never observed. This is not a measured failure rate. The behavior can reduce offline availability. No cross-account exposure established. Conditional deletion alone does not guarantee that the latest network response wins.

**Next decision.** Define whether each rejection invalidates the observed entry or every representation at that key. Keep explicit consumer invalidation distinct. For entry-specific rejection require one atomic store decision. Reading identity and deleting in separate awaits leaves another race. Review backward compatibility for existing CacheStore implementations.

### R13-03 · Medium · Borrowed client shutdown · Deletes can survive close

**Evidence.** dio_client.dart:489–511, cache/cache_runtime.dart:63–75,533–543,562–564,725–755 and README.md:1203–1208. Closing a borrower marks its cache closed but permits active requests to drain. The ordinary write path checks runtime.writable twice. The three internal delete paths do not apply that guard. The request's activity check covers cancellation and session identity (reliability/runner.dart:50–60).

**Trace.** An active network-first read has a candidate in a supplied store. Close its borrowed client while the response is pending. A matching non-storable 200 can still reach delete. The caller-owned store can change after close even though new write events are suppressed. Explicit use of CacheController by the application is a separate operation.

**Impact and next decision.** A second client sharing the store may lose the candidate and have pending writes rejected by the new revision. Decide if close forbids all internal mutations or intentionally permits invalidation. Verify store contents, revision and events for both owning and borrowing clients, including deletion already underway at close.

### Additional consistency boundaries

| Boundary | Existing safeguard | Residual limitation |
|---|---|---|
| Lookup and delivery | Revision read around lookup, then renewed checks before decoding and commit (cache/cache_runtime.dart:272–301,691–759) | Same-revision replacement does not revoke a snapshot already read. Decide whether snapshot delivery is acceptable. |
| 304 validation | Origin, request headers, conditional validators and revision checked (:457–543) | A rejected replacement write does not by itself reject delivery of the revalidated older snapshot. Distinguish invalidation from replacement. |
| Concurrent invalidation | Store-wide revision and per-entry ID (cache/memory_cache_store.dart:26–79) | Unrelated invalidations can suppress pending writes. Even deletion of an absent key advances the revision. |
| Authentication | Scope includes session identity, generation and authentication state (cache/cache_key.dart:84–107, dio_client.dart:335–393) | Rotation prevents usual access through the new scope. Deletion of old bytes is separate. Persistent adapters remain consumer-owned. |
| Offline fallback | Retry completes first, then eligible failures and freshness are checked (cache/cache_runtime.dart:303–350,438–453,777–785) | Caller storage failures can disable caching. Cache-only or strict storage mode surfaces a typed failure (:259–269). |
| Capacity | Entry and store limits plus oldest-entry eviction (cache/cache_config.dart:87–118, cache/memory_cache_store.dart:19–46) | Serialized size accounting excludes transient decoded data and allocation overhead. No peak-memory bound verified. |

## 5. Resource lifetime and cancellation

### R13-06 · Medium · Streaming memory · Repeated cancellation listeners

**Evidence.** transfer/execution.dart:74–89, transfer/dio_file_transfer_client.dart:191–234,312–358 and installed dio 5.11.1 lib/src/cancel_token.dart, whenCancel getter. Each wait creates a new continuation on the same cancellation future and races it against work. Upload and download loops do this for successive chunk reads. Winning a work race does not explicitly detach the cancellation continuation.

**Impact and next decision.** The number of registrations grows with chunks. Pending continuations may retain state until cancellation or collection and add work to late cancellation. No heap leak or numerical memory increase was measured. Compare equal byte counts at different chunk sizes, measure live heap during the stream and after completion, then measure end-of-stream cancellation latency. Check for bounded live state before changing the cancellation mechanism.

### R13-07 · Medium · Injected clock · Failure outside cleanup and reporting boundaries

**Evidence.** dio_client.dart:207–223,478–499, timing.dart:2–16 and transfer/dio_file_transfer_client.dart:295–302,507–549. Admission subscribes and increments active work before reading elapsed time outside the protected region. A throwing getter can strand registration and prevent last-lease release. Transfer event creation also reads the clock before checking the logging and metrics flags. An exception while reporting an already completed transfer can reach the failure path, which reads the clock again.

**Impact and next decision.** A custom clock failure may leave resources retained or turn successful publication into a reported failure. No failure observed with StopwatchClock. Define nonthrowing timing behavior or failure isolation and check release counts and terminal outcomes with a failing collaborator. This extends A12-03.

### Ownership checks

| Resource | Release or coordination mechanism | Remaining verification |
|---|---|---|
| File handle and path pair | Flush and close in finally, normalized in-isolate lease set, abort releases keys (transfer/platform_io.dart:12–39,108–118,159–182) | Native test covers lock, preserve, resume and publication. Process death, aliases and other isolates remain outside the lease. |
| Retry timer | Cancellation stops timer, completion detaches listener, budget rechecked after wait (reliability/retry.dart:152–203, reliability/runner.dart:165–209) | Cancel exactly at timer completion and during an auth generation change. Custom schedulers must settle. |
| Session persistence | Serialized provider queue, generation changes before notification and checks on both sides of async writes (auth/session.dart:49–77,94–168) | A provider Future that never settles blocks later queued work. Logout invalidates memory before persistent clearing finishes. Validate clear failure and subsequent login. |
| Refresh | One flight per coordinator and generation, identity check before clearing the active flight (auth/session.dart:178–248) | Exercise simultaneous 401s, a cancelled waiter and logout. Independent configurations do not share this guarantee. |
| Response streams | Adapter wrapper uses reference counts. Tokens cancelled and gates disposed on release (transfer/response_adapter.dart:9–55, transfer/execution.dart:30–67, transfer/response_gate.dart:14–33) | Test unopened, paused, retried and rejected responses together. Independent gate tests already cover unopened cancellation and delayed delivery. |
| Supplied writer or sink | Writes and optional flush awaited for a writer. Sink ownership stays with caller (transfer/transfer_destination.dart:114–157) | Sink acceptance cannot guarantee durable completion. A stalled user write or validator can delay cleanup beyond cancellation. |
| Shared Dio and observers | Idempotent leases and deferred last release (observability/shared_interceptor.dart:5–16, dio_client.dart:477–511) | Exercise partial constructor failure from A12-06 and shutdown with multiple borrowers. No new evidence of an ordinary double release. |

## 6. Next validation gates

1. **Recovery first.** Record original, target, partial, staging and backup bytes at every rename, restore and cleanup failure. Require recovery of the original after a failed overwrite and release of both path keys. Compare failures before and after the publication point.
2. **Cache isolation.** Reproduce the two successor-deletion schedules with controlled completion barriers. Include 200, 304, invalidation, late credential rejection, and borrowed close. Record entry identity and revision before and after each operation without logging payloads or credentials.
3. **Integrity and session state.** Reject a resumed payload at final validation, retry via 416, and exercise an obsolete memory session after a new owner begins. Require an explicit policy for untrusted partial bytes.
4. **Resource bounds.** Track active requests, registered listeners, adapter leases, timers, file handles and memory before, during and after cancellation. Verify exactly one logical terminal result and distinguish publication from cleanup failure.

These are proposed acceptance checks. No remediation, test creation, dependency changes or subsequent phase was performed.
