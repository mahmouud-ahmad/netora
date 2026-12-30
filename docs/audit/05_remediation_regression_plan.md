# Netora · Phase 1.5 Remediation plan and regression tests

**Decision proposed for review.** First protect the only recoverable copy of an existing file. Then protect newer cache entries and the owner of a supplied store. Keep these changes independently reviewable. The implementation remains at netora 0.5.0, revision `e89e540b3028dec597a3d1f75596ada6778f24d6`.

The [Phase 1.4 probes](04_fault_injection_concurrency.md) recorded behavior. The new external suite asserts proposed safety requirements. On the unchanged package **17 of 30 passed and 13 failed** in each of three test orders. All failures were assertion mismatches with the same evidence across runs. **Seven original tests passed** separately. No production changes, original test changes, fixes, dependency changes or CI configuration were made.

## 1. Deliverables and interpretation

The external bundle `netora-phase15-regression.zip` contains this plan, `regression_test.dart` and `results.csv`. The CSV records each test, its result by seed and the failing assertion where applicable. No user paths, SDK files or dependency caches are needed in the bundle. Test names retain Phase 1.4 finding IDs. Production paths below start in lib/src. Harness line references refer to the packaged file.

The following are proposed choices, subject to approval before implementation.

- An original file may survive at the target or in a recoverable backup. A backup that cannot be located by the owner requires a recovery mechanism even if the byte check passes.
- Response-driven eviction applies to the representation actually observed. Explicit invalidation remains authoritative. Local replacement order does not prove which response is newest on the server.
- Borrower close prevents new automatic mutations, including cleanup deletes. The application retains control of explicit invalidation. Already submitted storage transactions require a separate publication guard.
- A rejected integrity check does not authorize promotion of new bytes into a trusted resume prefix. Normal interruption may still preserve progress.
- Use at most one late token callback per transfer control as an initial measurable budget. This is a proposed engineering target. Heap usage and latency were not measured.

## 2. Sequencing and release gates

| Order | Work package | Priority | Tests currently failing / total | Gate before moving on |
|---|---|---|---:|---|
| 1 | F14-01 · Native recovery | P0 | 2/5 | Original bytes survive both injected failure paths. Ordinary overwrite and rollback continue to work. |
| 2 | F14-03 · Cache deletion | P0 | 2/9 | Successor and revision survive both late response types. Valid deletion and explicit invalidation still work. |
| 3 | F14-04 · Borrower close | P1 | 2/3 | All internal mutations use the same lifetime rule, including deletion. Depends on the storage decision in step 2. |
| 4 | F14-02 · Integrity and resume | P1 | 2/5 | Rejected content cannot become the next trusted prefix. Keep valid 416 completion. Review with step 1 before releasing transfers. |
| 5 | F14-05 · Memory session ownership | P1 | 2/2 | Completed and aborted sessions lose authority over the next owner. |
| 6 | F14-07 · Client admission | P1 | 1/2 | Borrowed transport returns to its initial interceptor count on both paths. |
| 7 | F14-06 · Cancellation lifetime | P1 | 2/4 | Callback growth is bounded and cancellation still interrupts live work. |

P0 blocks a reliability release recommendation. P1 remains required before a stable release unless a narrower contract is explicitly accepted. Each future change should include its focused tests and a run of all controls. A lower total failure count cannot compensate for a new failure in a previously passing case.

## 3. File safety

### F14-01 · Preserve the original across rollback failure

**Production anchors.** transfer/platform_io.dart:108–182, transfer/dio_file_transfer_client.dart:375–415 and transfer/transfer_errors.dart:23–40. **Harness.** Lines 43–182 and 309–338.

**Observed.** Both collision and restoreFault reached a checkpoint where the backup matched all original bytes. After the failed replacement, zero matching copies remained. The controls ok, cancelBefore and cancelAfter verified target contents, staging cleanup and the ability to reacquire the destination.

**Proposed change sequence**

1. Define the transaction states explicitly. Distinguish an untouched target, a protected backup, a published candidate, confirmed completion and recovery required. Record who currently owns the last good copy.
2. Prevent abort and recursive staging cleanup from deleting that copy. Restore only when safe, leave an unrelated competing destination intact and retain a discoverable backup if restore fails. Never infer ownership solely from a path existing.
3. Define the publication boundary. A cleanup error after irreversible publication must not trigger destruction of a usable target. Preserve the initiating failure and the rollback or cleanup failure. Review the existing TransferCleanupException envelope before expanding public types.
4. Release handles and path leases exactly once. Make recovery information available to the owning application without including sensitive paths in general diagnostic events.

**Additional checks before sign-off.** Exercise failed partial deletion, partial directory cleanup, failure of target removal, retry after failed recovery and simultaneous readers. Verify actual recovery from the retained copy and both exception causes. The current two failing tests establish byte survival only. Their injection hooks depend on the present activity-check order. Revalidate the hook location if the transaction is reorganized. A test that never reaches the fault is inconclusive.

### F14-02 · Preserve only trusted resume data

**Production anchors.** transfer/dio_file_transfer_client.dart:343–415,434–458, transfer/platform_io.dart:165–177 and transfer/transfer_destination.dart:104–110. **Harness.** Lines 339–431 and 543–591.

The preserve case expected the initial two bytes after validation failed. It found four, including the rejected suffix. retry416 then published rejected content without a new validator. delete, 416Validated and 416Rejected passed. The fixture intentionally rejects a known sequence. An active rejecting validator was respected.

**Plan.** Separate integrity rejection from interruption in the internal abort decision. Preserve the old prefix on rejection. Do not silently trust suspect staged bytes or advance reusable resume metadata. Apply the same rule to memory and native destinations. Keep ordinary interrupted preservation and validated completion as positive controls. Before changing TransferWriteSession, review third-party implementers and document limits for irreversible writer and sink destinations.

## 4. Cache consistency and shutdown

### F14-03 · Make response-driven deletion conditional at publication

**Production anchors.** cache/cache_runtime.dart:527–565,725–759, cache/cache_store.dart:12–25 and cache/memory_cache_store.dart:26–79. **Harness.** Lines 194–308.

The test seeds E, pauses A with its E validator, lets B publish F and verifies F directly before releasing A. The 200 and 304 no-store cases both left an empty key. A cacheable late response did preserve F. The suite also checks deletion when E is still current, reversed completion order, explicit entry invalidation and clear.

| State at mutation | Proposed storage outcome | Required observation |
|---|---|---|
| Same candidate, revision and active owner | Delete the candidate when policy requires it | Key absent, revision advances exactly once |
| New entry or different revision | Reject the old mutation | Preserve current identity and revision |
| Owner closed or operation invalid | Reject new automatic mutation | No spurious write or invalidation event |
| Explicit consumer invalidation | Retain existing semantics | Pending old write cannot resurrect the entry |
| 304 with an invalid delivery basis | Fail closed where required | No unvalidated body or destructive retry |

**Plan.** Inventory all three implicit delete sites, including late payload rejection at :734. Capture expected validation ID and revision at lookup. Require the store to compare identity, revision and liveness at the mutation point in one operation. An asynchronous read followed by unconditional deletion leaves a race. A skipped mutation must not advance the global revision. Keep a valid 200 network response deliverable independently of storage success.

**Compatibility decision.** CacheStore is publicly implementable. Consider an additive atomic capability before adding a required member. For legacy stores, avoid a fallback that silently performs unsafe key-only deletion or serves an entry that should have been invalidated. Define a conservative bypass or explicit capability requirement, document the effect on offline reads and review the release version before shipping. Require a persistent adapter conformance test with two clients before promising cross-process behavior.

**Additional checks.** Test an unrelated key, key reuse with the same payload and a new identity, storage exceptions, late credential rejection, and invalidation during a 304. The present stale-304 tests allow CacheValidationException or a response if the newer stored entry survives. They do not decide whether a historical snapshot should reach the caller.

### F14-04 · Apply the close boundary to internal deletion

**Production anchors.** dio_client.dart:489–511, cache/cache_runtime.dart:63–75,533–564,725–752 and README.md:1203–1208. **Harness.** Lines 194–308.

close-drop and close-304-drop lost E after a borrower closed. close-keep retained E. Require the same final validity check for every internal mutation. Keep the supplied store and Dio under caller ownership. Separate close from explicit cache administration. Follow up with a barrier inside a delayed store operation, an owning client, two borrowers and event counts. The current barrier pauses the transport before mutation starts.

## 5. Remaining resource and ownership work

| Finding and evidence | Proposed change | Additional acceptance evidence |
|---|---|---|
| F14-05 · transfer/transfer_destination.dart:59–111, harness:432–471. A stale commit after abort published byte 91. Repeated commit after normal completion also released B's lease. | Associate the lease with the active session. Terminal operations cannot alter a later session's snapshot or ownership. Specify rejected or harmless repeated operations. | Check stale reads and writes, repeated abort, rejection while B is active, then successful B publication. |
| F14-07 · dio_client.dart:207–223,478–499, harness:472–499. Failed clock left one extra interceptor. | Ensure every acquired subscription and active count has a protected release path. Define clock failure behavior before delivery and after publication separately. | Verify pending counts, listener removal and exactly one terminal outcome. The current test checks interceptor count only. |
| F14-06 · transfer/execution.dart:74–89, harness:500–542. Late cancellation fired 100 and 1,000 callbacks after equal numbers of waits. | Bound pending cancellation work per controller. Preserve prompt interruption and observe late errors from losing operations. | Keep waits1 and activeCancel passing. Measure memory and cancellation delay under equal byte volumes with different chunk counts. The counter uses an internal type and is not a heap profiler. |

## 6. Reproduction and verification

Platform tested: Windows x64, Dart 3.13.1, Dio 5.11.1, test 1.31.1. Use a disposable package copy at the named revision with the original ignored lock and resolved packages. Place regression_test.dart at that copy's root beside pubspec.yaml. All HTTP responses are local adapter fixtures. Native cases create synthetic directories under the process temporary directory and retain fixtures for inspection. Use a dedicated temporary directory when replaying. No real user target is needed.

After resolution, run from the isolated copy. The equivalent local runner used in this audit was the installed test-1.31.1/bin/test.dart with the explicit package map. To run via normal Dart tooling use the following commands.

```powershell
dart analyze --fatal-infos regression_test.dart
foreach ($seed in 15,150,1500) {
  dart test --reporter expanded --test-randomize-ordering-seed=$seed regression_test.dart
}
dart test --reporter expanded test
```

| Formal run | Exit | Passed | Failed | Skipped | Wall time |
|---|---:|---:|---:|---:|---:|
| Seed 15 | 1 | 17 | 13 | 0 | 11.635 s |
| Seed 150 | 1 | 17 | 13 | 0 | 11.356 s |
| Seed 1500 | 1 | 17 | 13 | 0 | 11.620 s |
| Original suite | 0 | 7 | 0 | 0 | Not timed separately |

The final test artifact passed static analysis with fatal infos. A preliminary 27-case run produced a nonstandard launcher exit despite completed JSON output. Those pilot results are excluded. The final direct runner used JSON reporting and returned exit 1 for assertion failures. Every final run contained the same 30 named cases and identical failure messages. Seeds change registration order. Completers force the cache interleavings. These results do not estimate random failure frequency.

- Regression file SHA-256 `B7D5D0AE1A5A6659DBA9E556B515B845026C305FDCB4C053062E0462EFE0C2E8`
- Baseline lock SHA-256 `B3AF12B745C1A6F62C10EF10F7ED29DFC9A6342B5B8B8D88F18C8CDCC605D192`

## 7. Change control

For each separately authorized implementation, retain the pre-change failure evidence, convert the matching external tests into maintained regression tests and rerun all three orders plus the original suite. Do not hide failures with skips or blanket exception handling. Compare the public export surface, error semantics and storage contracts against [Phase 1.1](01_project_baseline.md). Re-run native recovery on each claimed filesystem platform. Keep unverified platforms explicitly unverified.

If a change weakens a passing control, stop its rollout and revert only that isolated change through normal review. Preserve any recovery files and avoid broad cache clears during rollback. New storage formats need an explicit migration and rollback decision before release. No implementation phase has started.
