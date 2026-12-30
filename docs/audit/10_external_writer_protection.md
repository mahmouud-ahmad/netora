# Netora · Phase 1.10 · External writer protection

Windows x64 · Dart 3.13.1 · Dio 5.11.1 · ffi 2.2.0

## What changed

The [native destination](../../lib/src/transfer/platform_io.dart) captures an existing overwrite candidate at session admission. It verifies the target before moving it into private storage and verifies the captured backup again before publication. A target that was absent at admission never qualifies for overwrite. A replacement during the move can temporarily land in private storage. A failed verification attempts to return it only to a vacant name. If another writer has claimed that name, recovery retains the displaced file.

[Publication primitives](../../lib/src/transfer/file_publication.dart) use the new ffi dependency without changing package exports. The check for a vacant path supports diagnostics. The installation operation itself rejects an occupied name, including when a writer arrives after the check.

- Windows uses [MoveFileExW](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-movefileexw) without replace or copy flags. Rollback pins the [file ID and volume](https://learn.microsoft.com/en-us/windows/win32/api/winbase/ns-winbase-file_id_info) through a metadata handle. A separate exclusive handle verifies identity, last write time and a streaming SHA-256 digest before [file disposition](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-setfileinformationbyhandle) on that very handle. Neither matching contents alone nor a prior successful publication authorizes path deletion.
- POSIX uses [link](https://man7.org/linux/man-pages/man2/link.2.html) for installation and a private hard link to track the original. It cannot safely unlink an occupied shared name by verified handle. After publication, a failed check with an occupied target therefore leaves that target in place and reports a conflict. An unoccupied target can be restored. A filesystem without hard links cannot use this installation path.

## Recovery

A destination TransferException carries a TransferCleanupException with the initiating failure and the rollback error. If an original existed, inspect the recovery path on the underlying filesystem error in trusted code. If no original existed there is no backup. Check the target and recovery contents, coordinate writers, and recover to a vacant location. Never blindly retry overwrite. A second failure during recovery preparation can leave a private file named restoring. Abort cannot recursively remove the recovery directory.

## Verification

The 54 project Dart files in the isolated working copy matched the workspace. The Phase 1.5, 1.8 and 1.9 external test files retained their original hashes. The 13 Phase 1.9 cases previously had four passes and nine failures per order. All 13 now passed in each run, including a real child process, identical-byte replacement, in-place edits, offline client cleanup, and the publication and restoration gaps.

| Suite | Tests per order |
|---|---:|
| Previous project tests | 35 |
| [New project regression cases](../../test/file_publication_test.dart) | 9 |
| External Phase 1.5 | 30 |
| External Phase 1.8 stress | 11 |
| External Phase 1.9 | 13 |
| Total | 98 |

The test runner used seeds 19, 190 and 1900 with concurrency limits 1, 8 and 8. All 294 executions passed. A separate 5 MiB plus 53 byte fixture with a Unicode name verified cancellation, an edit with the timestamp restored, and successful overwrite.

Static analysis with fatal infos, format verification and git diff checks passed. The Phase 1.1 export comparison matched all 759 declarations. The file transfer example ran on the VM and as a Windows executable and compiled to JavaScript.

## Limits

Only Windows was exercised natively. POSIX post-publication cancellation can require manual recovery even without a competing writer, so the Windows expectation of automatic restoration in that case does not carry over. No browser runtime, hostile directory, filesystem crash, memory-mapped writer, remote storage or concurrent ownership of the partial path was tested. Treat staging and partial paths as private. Native identity checks require privileges and filesystem support. Full reads of the existing and staged files add I/O and CPU work. Exclusive verification can fail when another application holds the file open.
