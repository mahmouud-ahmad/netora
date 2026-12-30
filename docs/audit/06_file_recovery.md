# Netora · Phase 1.6 File integrity and backup recovery

Base revision `e89e540b3028dec597a3d1f75596ada6778f24d6` · netora 0.5.0 · Windows x64 · Dart 3.13.1 · Dio 5.11.1

## Outcome

The [Phase 1.5](05_remediation_regression_plan.md) file recovery, integrity and memory write-session cases passed. Cache behavior, general cancellation performance and clock handling were outside this change. The original seven tests are unchanged.

| Finding | Before | Final validation |
|---|---|---|
| F14-01 · Native recovery | 3/5 passed | 5/5 in each of three orders |
| F14-02 · Integrity and resume | 3/5 passed | 5/5 in each of three orders |
| F14-05 · Memory session ownership | 0/2 in the Phase 1.5 baseline | 2/2 in each of three orders |

## Behavior and evidence

- **Rollback.** `lib/src/transfer/platform_io.dart` protects the backup if restoration fails. A terminal session cannot subsequently clear the staging directory during abort. Publication and restoration check for an occupied target. The original failure and rollback error are available through the destination exception's nested cleanup cause. The new competing-file test reads the retained bytes, reacquires the lease, moves the conflicting fixture aside and restores the original from the reported path.
- **Completed publication.** Cleanup occurs outside rollback. A non-empty staging directory test forces cleanup to fail and verifies the published target and unexpected file both survive. Inspect the target before retrying after a cleanup error. See the [recovery instructions](../../README.md#streaming-download-and-destinations).
- **Integrity.** `lib/src/transfer/dio_file_transfer_client.dart` signals discard on length mismatches and validator rejection or exceptions. The internal staged-session capability in `lib/src/transfer/write_session.dart` is excluded by the existing export list. Built-in native and memory destinations keep the previous prefix. A later 416 cannot promote the rejected suffix in the tested sequence. Valid resume still succeeds. Applications should continue validating every retry.
- **Memory.** `lib/src/transfer/transfer_destination.dart` rejects access after a session is finished. A stale commit cannot publish old bytes or release another writer's lease.

## Verification

The pre-change run reproduced collision, restoreFault, preserve and retry416 failures. The unchanged external regression file matched Phase 1.5 SHA-256 `B7D5D0AE1A5A6659DBA9E556B515B845026C305FDCB4C053062E0462EFE0C2E8`. All 43 lib and test files in the isolated final run matched the workspace by SHA-256. Tests used the installed test 1.31.1 runner with the resolved package map and expanded output.

| Check | Result |
|---|---|
| Original request_options and transport_lifecycle suites, run separately from additions | 7/7 |
| Project test directory including [seven new cases](../../test/file_recovery_test.dart) | 14/14 |
| External regression_test.dart filtered by `F14-0[125] ` with seeds 15, 150 and 1500 | 36/36 executions, 12 unique tests |
| `dart analyze --fatal-infos .` | No diagnostics |
| `dart format --output=none --set-exit-if-changed .` | 49 files, 0 changes |
| Phase 1.1 export inventory comparison | All 759 explicit exported declaration records matched after excluding line positions. The barrel is unchanged. |
| Offline file_transfer example | VM upload, download, resume and cancellation completed. JavaScript compilation succeeded. |

## Limits

Retaining a backup can require manual recovery and extra disk space. Never infer the original target from directory order. The occupancy check and rename are separate filesystem operations. No cross-process exclusion, power-loss durability or protection against hostile filesystem changes is claimed. Native behavior was exercised on Windows only. JavaScript runtime behavior, third-party destination rollback and all possible OS failure sequences remain unverified. No dependencies or public interfaces were changed.
