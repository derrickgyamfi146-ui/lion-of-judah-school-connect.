# Android database file-promotion recovery experiment

**Status: isolated proof-of-concept. It is not the production database migrator.**

## Why promotion needs its own safety proof

A SQLCipher export that passes integrity checks is not sufficient. The app must also switch from the current plaintext database filename to a verified encrypted file without losing pending attendance, fee, result or admission work when Android kills the process. The original database must remain recoverable until the school approves a retention and rollback policy.

## Experimental implementation

The isolated helper lives at `poc/sqlcipher_schema_poc/lib/crash_safe_file_promotion.dart`. It models the file-switch phase only after a candidate encrypted database has been closed and independently verified.

The helper uses three distinct files in one app-private directory:
- the live database path;
- the staged encrypted candidate;
- the retained plaintext backup.

A small versioned journal is stored through Android secure storage. It records the migration phase and file paths, not the database key. The helper supports the `promoting`, `rollback_pending` and `complete` phases.

Normal promotion is:

1. Validate that all paths are distinct and in the same directory.
2. Verify the staged encrypted candidate before touching the original.
3. Persist the migration journal.
4. Rename the original live file to the plaintext backup path.
5. Rename the staged encrypted file to the live path.
6. Reopen and verify the promoted encrypted file.
7. Mark the journal complete and retain the plaintext backup.

Recovery examines both the journal and current file layout. If the staged candidate or promoted file cannot be verified, the helper records rollback intent, moves the candidate aside, restores the original database path and clears the journal only after the original is back in place. It does not delete the only known-good copy.

## Automated emulator coverage

The proof suite completed with 18 passing Android-emulator tests on 4 December 2026 (workflow run `47298237174`, PR #71).

- `current_schema_crash_recovery_test.dart` uses the actual version-16 production `LocalDatabase` schema with synthetic student and pending outbox rows. It exports the database through SQLCipher, verifies the staged encrypted file, simulates process interruption immediately after promotion, and uses a fresh coordinator to recover and verify the real encrypted database. The plaintext backup is retained and checked for the same synthetic unsent work.
- `crash_safe_file_promotion_test.dart` uses small synthetic marker files to exercise the journal/rename state machine at each interruption point, post-promotion verification failure, rollback interruption, and invalid cross-directory paths.
- `key_loss_after_backup_recovery_test.dart` simulates the encryption key becoming unavailable after the original file has moved to backup and verifies that the original is restored.
- The separate schema export and multi-row tests validate SQLCipher data preservation and encrypted WAL behavior.

The marker-file tests verify the file-state machine, not database encryption. The end-to-end current-schema test does verify a real SQLCipher-exported synthetic database, but it still runs inside an emulator and on a disposable test key.

## Limits that remain

The proof does not demonstrate:
- an actual Android process kill, kernel crash or physical power cut at each filesystem operation;
- durable file and directory sync behavior across OEM filesystems;
- locking all production SQLite connections, stopping new writes and sync, or migrating while teachers are using the app;
- a live migration with real WAL/SHM sidecars from an existing installed app;
- a broad production-data corpus and all possible SQLite value/type combinations;
- a production Android Keystore key, its recovery on a replacement device, or a school-approved recovery secret;
- a complete physical-device upgrade, backup/restore and rollback rehearsal.

Before production implementation, a separately reviewed migrator still needs an exclusive database lock, a WAL checkpoint and closed connections, free-space checks, a durable migration journal, complete row-by-row equivalence checks, same-filesystem promotion, real-device crash/power-loss tests, backup/restore rehearsal and a documented lost-device/recovery process.

## Explicitly unchanged

- The production app continues to open the existing plaintext SQLite database.
- No production manifest, backup rules, startup path, database filename, app ID or signing identity has changed.
- The POC does not delete or rewrite a production database and uses only synthetic data and disposable keys.
