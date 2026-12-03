# SQLCipher current LocalDatabase schema proof of concept

**Status: isolated Android experiment. It does not change the production app's database driver or startup path.**

This package depends on the production Flutter package by local path and opens the actual `LocalDatabase` implementation at schema version 16. It writes synthetic records to each current table and tests a SQLCipher export using a disposable test key.

## What the emulator test checks

- The current production schema is at version 16 and all 16 expected app tables exist.
- Every table receives synthetic test data, including student/class cache, attendance draft, offline outbox, fees, guardian snapshots, results, preview data, and separately encrypted admission-draft fields.
- The SQLCipher export preserves table names, index names, row counts and `PRAGMA user_version`.
- `PRAGMA integrity_check` returns `ok`; `foreign_key_check` returns no rows.
- Pending attendance and fee operations and the encrypted-admission draft ciphertext remain present.
- The plaintext original remains readable and unchanged after export.
- Ordinary SQLite cannot query the encrypted result, and a wrong key is rejected.

The POC key and data are synthetic. This does not test Android Keystore key recovery, a production key lifecycle, backup/restore, active SQLite WAL/SHM handling during a live app session, file-switching, sudden power loss, or physical devices.

## Explicitly not enabled in production

- No SQLCipher dependency is added to the real app's `pubspec.yaml`.
- No production startup, repository, database filename, Android manifest, backup rule, application ID or signing identity is changed.
- No existing phone database is migrated, overwritten or deleted.
- Do not add real learner, guardian, staff, fee, result or attendance details to this experiment.

The test must pass against the exact current schema before a separately reviewed, crash-safe production migration can be designed. It is evidence for schema export only, not approval to activate SQLCipher in the app.
