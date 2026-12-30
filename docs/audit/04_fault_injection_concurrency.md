# Netora · Phase 1.4 Fault injection and concurrency

**Decision.** Treat overwrite recovery as a release blocker for reliable file replacement. A failed restore left no original bytes in either of two independent fault scenarios. A delayed non-storable response also removed a newer cache entry. Both behaviors from [Phase 1.3](03_reliability_concurrency_resources.md) were reproduced using the existing implementation. No remediation was attempted.

## 1. Evidence and isolation

- netora 0.5.0 at `e89e540b3028dec597a3d1f75596ada6778f24d6`, Windows x64, Dart 3.13.1, Dio 5.11.1. A separate working directory held a copy of the package, its existing lock, package map and dependency graph. Netora resolved to the copy through the relative package root. The installed dependency cache was shared.
- All 52 tracked inputs in the copy matched the original by SHA-256 after execution. The original source and tests were never instrumented. The harness is a separate Dart program outside both package trees. It creates fresh synthetic fixture directories and uses an in-process Dio adapter. Fault scenarios do not contact an HTTP service. Only the original test launcher attempted registry access.
- **24 scenarios × 20 rounds = 480 observations**, in one VM process, exit 0 in 4.434 seconds. Fresh state per scenario. An independent JSONL check found one result per scenario per round, identical after ignoring the round field. These are deterministic reproductions under selected preconditions. They give no estimate of production frequency. Exit zero means the harness saw its expected observations, including undesirable ones.
- Original suite check in the copy: `dart test --reporter expanded` exited 65 after 22.717 s during Pub resolution because the registry socket failed for lints. Running the installed runner directly with `dart --packages=.dart_tool/package_config.json <pub-cache>/test-1.31.1/bin/test.dart --reporter expanded` exited 0 in 20.561 s, all seven tests passed. No dependency upgrade. Two preliminary harness errors (invalid const construction and recursion in the IO override) were corrected only in the external probe. All pilots excluded from totals.
- Evidence bundle **netora-phase14-evidence.zip** is outside the repository. It includes the report, lab.dart and evidence.jsonl. Section references to lab.dart refer to that frozen harness. Production paths below start in lib/src. Each listed mode ran 20 times.

## 2. File safety

### F14-01 · High · Original backup lost after rollback failure · R13-01 reproduced

**Affected code.** transfer/platform_io.dart:127–182 and transfer/dio_file_transfer_client.dart:375–415. Harness lab.dart:40–166,288–317.

Each case writes a three-byte original and downloads four different bytes through DioFileTransferClient into a native destination with overwrite enabled. A delegating session calls the library activity check first, then the probe hook. At the second checkpoint the harness reads the actual backup, compares all original bytes and verifies the target is absent. After the operation settles it recursively inspects only that case's temporary directory.

| Mode | Injection | Actual result in every round |
|---|---|---|
| ok | None | New four-byte file published |
| cancelBefore | Throw cancellation after backup, before staged rename | Original restored exactly |
| cancelAfter | Throw cancellation after staged rename, before final cleanup | Original restored exactly |
| collision | Create a directory at the vacant target path after backup | Destination error. Only the conflicting directory remained. No original copy |
| restoreFault | Same interruption as cancelBefore plus one injected failure of backup rename | Destination error. Target missing and case directory empty |

**Interpretation.** The collision case used real Windows filesystem operations and simulates another writer. The second probe used a scoped IOOverrides wrapper to reject only restoration after a real backup move. The native session and abort logic ran unchanged. The interruption is a thrown RequestCancelledException at a defined checkpoint, not a timing test of the public token. Compared with cancelBefore, adding the restore error alone changes the outcome from recovery to loss. The error reaching the caller was a destination failure.

The backup shares the staging directory. A failed restore can leave the session unfinished. The download's finally invokes abort, whose recursive cleanup removes that directory. This is demonstrated loss of disposable bytes, not evidence that any user file was affected. No claim about power failure, secure erasure or crash durability.

**Acceptance gate.** A failed overwrite must retain the old bytes at the target or in a recoverable backup. Preserve both the initiating and rollback failures. Exercise both cases again before approving the recovery contract.

### F14-02 · Medium · Rejected content survives opt-in preservation · R13-04 reproduced

**Affected code.** transfer/dio_file_transfer_client.dart:343–415,434–458 and transfer/platform_io.dart:165–177. Harness lab.dart:318–415.

A two-byte native prefix received a matching 206 carrying two more bytes. The validator read the full staged sequence and rejected it. Neither first request published the target.

| Mode | Partial after rejection | Follow-up |
|---|---|---|
| delete (default) | Original two bytes only | No follow-up attempted |
| preserve | All four rejected bytes | Matching 416 with a rejecting validator failed again. A subsequent matching 416 without a validator published the same four bytes and consumed the partial |

The fixture deliberately rejected a known sequence. No actual corruption or active validator bypass was demonstrated. A caller that changes validation policy between attempts can publish previously rejected content. **Acceptance gate.** Decide whether integrity failures may replace trusted partials and require consistent validation on resumed completion.

## 3. Cache consistency and shutdown

### F14-03 · High · Late response removes a successor · R13-02 reproduced

**Affected code.** cache/cache_runtime.dart:422–441,470–480,527–565,738–759 and cache/memory_cache_store.dart:26–46,62–65. Harness lab.dart:183–287.

The fixture uses the real MemoryCacheStore, a fixed UTC clock, one key and networkFirst. Seed E at revision 0. Pause A in the adapter after it sends E's conditional header. Let B finish on the same key. Read the store directly and require F before releasing A. Completers establish ordering without scheduling sleeps. Only response status and cacheability vary across paired controls.

| Mode | Late A response | Before → after | Revision | A received |
|---|---|---|---|---|
| race-keep | 200 cacheable | F → F | 0 → 0 | A, network |
| race-drop | 200 no-store | F → empty | 0 → 1 | A, network |
| race-304-keep | 304 cacheable | F → F | 0 → 0 | E, revalidated |
| race-304-drop | 304 no-store | F → empty | 0 → 1 | E, revalidated |
| reverse-drop | A deletes first, B's earlier conditional request finishes last | E → empty | 0 → 1 | A, network |
| alone-drop | A alone, 200 no-store | E → empty | 0 → 1 | A, network |

The controls distinguish a guarded write from a key-only delete. Replacing E with F keeps the store revision unchanged. E's identity prevents an old replacement write from overwriting F. The delete path can still discard F. In the reverse order, the revision advance prevents a pending write from repopulating the entry. A revalidated response can also return E while the store retains F. The meaning of “newer” here is local publication order, not a server-side version comparison.

**Impact and gate.** A consumer may lose the latest stored representation for offline use. Decide whether each no-store response should invalidate an entire key or only the candidate it observed. Verify that decision on both 200 and 304 paths against concurrent replacement. No cross-account exposure or external storage behavior was tested.

### F14-04 · Medium · Borrowed client can still delete after close · R13-03 reproduced

**Affected code.** dio_client.dart:489–511, cache/cache_runtime.dart:67–75,533–564,738–752 and README.md:1203–1208. Same harness as F14-03. After seeding E, pause A, close the borrower or invalidate, then release A. Each scenario uses a supplied store and injected Dio.

| Mode | Action while paused | Before release → final | Revision |
|---|---|---|---|
| close-keep | Close, then cacheable 200 | E → E | 0 → 0 |
| close-drop | Close, then no-store 200 | E → empty | 0 → 1 |
| close-304-drop | Close, then no-store 304 | E → empty | 0 → 1 |
| clear-keep | Clear, then cacheable 200 | empty → empty | 1 → 1 |
| invalidate-keep | Invalidate entry, then cacheable 200 | empty → empty | 1 → 1 |

**Impact and gate.** An application can observe a mutation to its supplied store after borrower shutdown. Explicit invalidation correctly prevented late writes in these controls. Specify whether shutdown permits late invalidation and require a consistent event and revision contract. Owned transport shutdown was not exercised.

## 4. Resource lifecycle

| ID and severity | Source and stimulus | Repeated observation | Impact and acceptance gate |
|---|---|---|---|
| F14-05 · Medium · R13-05 | transfer/transfer_destination.dart:59–111, lab.dart:416–446, stale | Abort A, start B. A competing begin initially fails. Committing A after abort publishes its byte and permits a third begin while B is active. | Direct session misuse breaks exclusivity. Require terminal sessions to lose publication and lease authority. Ordinary download was not shown to issue this sequence. |
| F14-06 · Medium · R13-06 | transfer/execution.dart:74–89, lab.dart:478–521, waits1, waits100, waits1000 | After 1, 100 and 1,000 successful waits, later cancellation invoked exactly 1, 100 and 1,000 callbacks respectively in each round. | A forwarding future counted the real internal wait registrations on one token. Late callback work grows with completed waits. Profile live memory and latency separately. No persistent heap leak established. |
| F14-07 · Medium · R13-07 | dio_client.dart:207–223,478–511, lab.dart:447–477, normalClock and failedClock | Metrics added one interceptor to injected Dio. Normal close returned to baseline. With an elapsed getter throwing at admission, one extra interceptor remained after close. | A borrowed transport retains registration following collaborator failure. Require balanced release on admission failure. The separate post-publication timing path was not tested. |

## 5. Reproduction and follow-up

Use an empty disposable directory with the evidence bundle extracted at its root. Place a separate package copy at `repo/` from the revision above. Include the same ignored lock and resolve its package map inside the copy. The harness uses the production internal TransferControl import for callback counting. No package source, package cache, real credentials or fixture directories are bundled.

```powershell
dart --packages=repo/.dart_tool/package_config.json lab.dart 20 > replay.jsonl
```

The program requires a package under repo and no pubspec at its own root. It creates fresh fixtures per invocation. Compare results by round and mode, ignoring order for aggregation. Run on Windows for comparable native behavior. SHA-256 hashes of the formal evidence files follow.

- lab.dart · `14AFD666ECFADD4DC0035262BC2689361BB77AE4B66F17D9B23CC19EE694FF81`
- evidence.jsonl · `306E5A4E296631FC53E9E942D5DAD3960675B2DEEE141035137A2EB0B88FAB02`
- pubspec.lock · `B3AF12B745C1A6F62C10EF10F7ED29DFC9A6342B5B8B8D88F18C8CDCC605D192`

**Recommended order for a separately approved phase.** Establish the backup survival invariant first. Decide cache deletion semantics and shutdown behavior together. Then specify integrity rejection and stale-session handling, followed by cancellation profiling and clock failure containment. Preserve the controls when converting reproductions into future regression tests. No repairs, dependency upgrades or original test changes were made.
