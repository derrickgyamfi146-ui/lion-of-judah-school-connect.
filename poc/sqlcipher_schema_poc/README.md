# SQLCipher current LocalDatabase schema proof of concept

**Status: isolated Android experiment. It does not change the production app's database driver or startup path.**

This package depends on the production Flutter package by local path and opens the actual `LocalDatabase` implementation at schema version 16. It writes synthetic records to each current table and tests a SQLCipher export using a disposable test key.

## What the emulator test checks

- The current production schema is at version 16 and all 16 expected app tables exist.
- Every table receives synthetic test data, including student/class cache, attendance draft, offline outbox, fees, guardian snapshots, results, preview data, and separately encrypted admission-draft fields.
- The SQLCipher export preserves table names, index names, row counts and `PRAGMA user_version`.
- The test reads every row in each of the 17 expected tables, normalizes its column values, and compares the complete synthetic fixture against the SQLCipher export. It also compares the original plaintext source with the same fixture after export.
- `PRAGMA integrity_check` returns `ok`; `foreign_key_check` returns no rows.
- Pending attendance and fee operations and the encrypted-admission draft ciphertext remain present.
- The plaintext original remains readable and unchanged after export.
- Ordinary SQLite cannot query the encrypted result, and a wrong key is rejected.

Additional isolated tests now exercise a randomly generated 256-bit test key through `flutter_secure_storage` and a journaled same-directory file-promotion helper. The helper tests simulated process stops around journal writes, renames and rollback, and keeps the plaintext backup. These tests use disposable keys and synthetic marker files; they do not prove that a real SQLCipher database can be safely promoted through a device crash.

The POC key and data are synthetic. This does not test Android Keystore key recovery after reinstall/device replacement, production key rotation, Android cloud/device-transfer backup and restore, active SQLite WAL/SHM handling during a live app session, physical power loss, or OEM-specific filesystem behavior.

## Explicitly not enabled in production

- No SQLCipher dependency is added to the real app's `pubspec.yaml`.
- No production startup, repository, database filename, Android manifest, backup rule, application ID or signing identity is changed.
- No existing phone database is migrated, overwritten or deleted.
- Do not add real learner, guardian, staff, fee, result or attendance details to this experiment.

The emulator tests are evidence for schema export, synthetic key storage and a simulated file-promotion state machine only. The export test compares all column values for the synthetic records it inserts (one fixture row per expected table); it does not cover a representative multi-row corpus or every possible value/type combination. It is not approval to activate SQLCipher in the app. A production migration still requires integration with an actual existing app database, active WAL/SHM handling, crash/power-loss and physical-device testing, plus school-approved key recovery and backup/restore.
