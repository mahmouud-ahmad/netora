# Netora · Phase 1.7 Cache consistency and resource lifetime

Base revision `e89e540b3028dec597a3d1f75596ada6778f24d6` with Phase 1.6 changes · Windows x64 · Dart 3.13.1 · Dio 5.11.1

## Results

The [Phase 1.5 suite](05_remediation_regression_plan.md) reproduced four cache failures before the cache changes. The first full run after the cache changes passed 27/30. The remaining three failures were addressed in the approved cancellation and clock scope.

| Finding | Reproduced failures | Final result per order |
|---|---|---|
| F14-03 · Conditional eviction | race-drop, race-304-drop | 9/9 |
| F14-04 · Borrowed client close | close-drop, close-304-drop | 3/3 |
| F14-06 · Cancellation | waits100, waits1000 | 4/4 |
| F14-07 · Client admission | failedClock | 2/2 |
| F14-01, F14-02, F14-05 · File and session regressions | Already passing after Phase 1.6 | 12/12 |

## Publication and close

The response paths for an uncacheable 200, an uncacheable 304 and credentials discovered at commit all use the same guarded eviction. Only the candidate observed during lookup can be retired. A conflicting network 200 can still be delivered. A 304 requiring eviction fails validation if retirement cannot be confirmed.

- MemoryCacheStore compares the store revision and entry validationId and removes the entry in one synchronous operation. A conflict changes neither the revision nor the successor.
- Custom stores receive a conditional write with both comparisons and a live validity callback. The expired version-1 marker has no body or validators. Lookup reports a miss and retains its identity for replacement. It uses capacity until replacement or pruning. The write preserves the store revision.
- Custom implementations must check all guards atomically at publication, including after asynchronous preparation. The existing public interface cannot enforce this inside an adapter. No unconditional delete follows the write.
- Closing the client prevents subsequent automatic publication and eviction. Retained client controllers reject new administrative calls with StateError. Close cannot undo explicit work already submitted to a store. Direct owner access and standalone controllers remain independent.

## Cancellation and timing

TransferControl registers one cancellation callback per control and retains only outstanding waiters. It observes losing work errors after cancellation. Callback counts measure listener growth, not heap usage. Initial request timing runs inside the cleanup boundary. Failed reporting samples produce zero duration without reversing completed work. Admission and budget checks still read the clock directly.

## Verification

- An isolated copy matched the workspace library and test file hashes. All 14 previous tests passed separately. The complete project suite passed 35/35, including 17 [cache cases](../../test/cache_consistency_test.dart) and four [resource cases](../../test/resource_lifetime_test.dart).
- The unchanged external regression suite passed 30/30 for each ordering seed 15, 150 and 1500. Its SHA-256 was `B7D5D0AE1A5A6659DBA9E556B515B845026C305FDCB4C053062E0462EFE0C2E8`.
- The Phase 1.1 declaration inventory retained all 759 public declarations. Only a private field initializer differed in the public constructor source. Both new store and controller helpers are hidden from the package exports.
- `dart analyze --fatal-infos .`, formatting and `git diff --check` passed.
- All five offline examples ran successfully on the Dart VM. The caching and file transfer examples also compiled to JavaScript. Browser execution was not tested.
