# Android database file-promotion recovery experiment

**Status: isolated proof of concept. Not a production migration implementation.**

## Why this exists

An encrypted SQLite export is not safe to use merely because the export passes integrity checks. The app must also survive process termination while switching the normal database filename from the existing plaintext file to the encrypted copy. The original database may contain unsent attendance, results, fee records, and admissions drafts, so an interrupted switch must not silently replace it with an empty database.

## Experimental protocol

The isolated helper in `mobile/tooling/sqlcipher_poc/lib/crash_safe_file_promotion.dart` models the file-switch phase after a staged encrypted file has already been closed and independently verified.

It uses three distinct files in the same directory:

- live database path: the normal application database filename;
- staged file: the verified encrypted candidate;
- plaintext backup: the original source, retained after successful promotion.

It stores a small versioned journal in Android secure storage. Its states are `promoting`, `rollback_pending`, and `complete`.

Normal promotion is:

1. Verify the staged encrypted candidate.
2. Persist the promotion journal before touching the original file.
3. Rename the live plaintext database to the backup filename.
4. Rename the staged encrypted candidate to the live filename.
5. Re-open and verify the promoted candidate.
6. Mark the journal complete while retaining the plaintext backup.

Recovery uses the journal plus the actual file layout. It can resume after the journal is written, after the original is moved to backup, or after the encrypted candidate is promoted but before completion is recorded.

If the staged candidate cannot be verified after the original has moved to backup (for example, the SQLCipher key is no longer available), the helper records `rollback_pending`, restores the original database to the live filename, keeps the candidate staged, and clears the journal only after the original path is restored. It also rolls back if post-promotion verification fails. A later launch can resume an interrupted rollback.

## Automated test coverage

The Android integration tests use real temporary files plus the Android secure-storage plugin. They test:

- normal promotion, backup retention and repeated recovery;
- simulated process stop immediately after journal persistence;
- simulated process stop after the original file is renamed to backup;
- simulated process stop after the encrypted candidate is renamed to the live path;
- refusal to move the original if the candidate fails verification;
- fail-closed behaviour when the key is unavailable before the first file rename;
- restoration of the original database path if the key becomes unavailable after the original was moved to backup;
- rollback after post-rename verification fails;
- restart recovery when rollback itself was interrupted after its journal was persisted;
- rejection of paths that would cross directories.

The source/candidate file contents in these tests are text markers. The tests prove the file-state machine and Android secure-journal integration, not that the marked candidate is a real encrypted database. Real SQLCipher export/integrity is tested separately by `sqlcipher_migration_export_test.dart`.

## Limits that remain

This is a simulated process-interruption test, not a physical power-cut test. It does not prove durability against sudden power loss, kernel crash, filesystem corruption, storage exhaustion, or OEM-specific filesystem behaviour. Dart file rename is exercised only on the CI Android emulator. The helper also does not checkpoint or close a production database, handle SQLite WAL/SHM sidecars, count/compare all production tables, or manage application startup and repository wiring.

Before production use, a reviewed implementation still needs:

- explicit single-process/database-lock ownership so no other connection writes during export and switching;
- clean WAL checkpoint/close and sidecar handling;
- durable file and directory sync guarantees supported by Android;
- verification using the actual school database schema, all records, queued operations, metadata and encrypted admission drafts;
- a transactionally defined journal/key lifecycle and tested Android backup exclusions/recovery;
- real-device tests on Android 14 and the minimum supported Android version, including low storage and forced termination at every state boundary;
- app update-over-install tests using the existing application ID and signing key;
- a recovery procedure for a missing key, corrupt staging copy, and lost/replaced phone.

## Explicitly unchanged

- No production database, app startup path, Android manifest, backup configuration or dependency was changed.
- No signing identity, application ID, Firebase project or release APK was changed.
- No real school data or production encryption key was used.
- PR #33 remains a draft proof of concept until a separate production review authorizes the next change.
