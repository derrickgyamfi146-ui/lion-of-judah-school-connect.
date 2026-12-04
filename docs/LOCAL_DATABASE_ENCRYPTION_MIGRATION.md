# Local Database Encryption and Migration Release Plan

**Status: design and release criteria only. Production SQLite remains plaintext at schema version 16. Do not enable SQLCipher in the production app from this document alone.**

## Evidence already obtained

The isolated SQLCipher proof-of-concept is merged into `main` through PR #71 (merge commit `82662d73c97c9768ee5641696c36e5712b2ac376`). Its Android emulator run for the identical source tree completed successfully on 4 December 2026 (workflow run `47298237174`): **18 tests passed**.

The proof uses the actual production `LocalDatabase` implementation at schema version 16, temporary database files, synthetic records and disposable test keys. It now covers:

- **Current schema export:** expected table and index names, row counts, schema version, every column value in the fixture across all 17 expected tables, original-source unchanged, SQLCipher `integrity_check`, empty `foreign_key_check`, wrong-key rejection and ordinary-SQLite rejection.
- **Multi-row equivalence:** three synthetic rows in each of five critical tables (`cached_students`, `cached_fee_invoices`, `fee_payment_drafts`, `student_result_drafts` and `sync_outbox`). Nulls, empty strings, numeric values, pending/failed/synced/conflict states, retry metadata and receipt fields are compared between source and encrypted export.
- **WAL sidecar:** a separate SQLCipher database is opened in WAL mode; a committed synthetic record creates a WAL sidecar; the known plaintext marker is absent from the sidecar bytes; a second read-only SQLCipher connection can read the committed record while the writer remains open; the record remains readable after a normal close/reopen, with integrity checks passing.
- **Key and recovery proof:** an Android emulator stores and reads a randomly generated 256-bit test key through secure storage; synthetic file-promotion tests exercise journal/rename interruptions, rollback and key-unavailable recovery while retaining the original plaintext backup.

These are useful results for the export format, representative multi-row value preservation, synthetic WAL-sidecar confidentiality, and the simulated promotion state machine. They are **not** evidence that an existing production phone can be migrated safely. In particular, the proof does not exercise the live app's active database and WAL/SHM files during a real migration, actual power loss or OEM filesystem behavior, a physical phone, a production Keystore key, a school-approved recovery secret, app-data restoration/device replacement, a broad real-world multi-row dataset, or a completed backup/restore rehearsal on a replacement device. The WAL check is isolated and synthetic; it is not a test of migration while teachers are using the live database.

The tests do not change the production app database driver or startup path, and no production database file is migrated, overwritten or deleted.
## Non-negotiable safety rules

1. Never delete the existing database to make encryption work.
2. Never change the Android application ID, signing identity, or production database filename as a shortcut.
3. Never open an empty database and silently continue when the encrypted database fails to open. A wrong/missing key must produce a recovery state, not an apparent first-run state.
4. Never fall back to plaintext reads after encryption is enabled.
5. Stop all writes and sync while a migration is running. Do not migrate while a teacher is entering attendance or a payment.
6. Preserve every table, index, row value, pending outbox operation, draft, metadata value and schema version.
7. Keep synthetic data until the complete migration, restore, device-loss and school-approval gates have passed.

## Key design — decision required before implementation

The database key must be generated from a cryptographically secure random source. Use a high-entropy key (for example, 256 random bits); do not derive the SQLCipher key directly from an email, PIN, Firebase password or school name. Do not hard-code it or log it.

The chosen Android secure-storage implementation must protect the key using Android Keystore-backed facilities. The key must not be stored beside the database, in ordinary preferences, in source control, in build variables, or in crash logs. The implementation must be reviewed against the exact Android API levels and plugin version used by the app.

**Device protection and recovery are separate requirements.** A key protected by one phone's Keystore may not be usable after app-data removal, factory reset, device replacement or restore to another phone. The project currently has no deployed canonical school database from which every pending operation can be reconstructed. Therefore, choosing device-only key storage without an approved recovery plan could permanently lose unsynced drafts.

Before implementation, school management must approve one recovery model and its operator procedure:

- **Server-backed reconstruction:** suitable only after the shared API/database is deployed, verified backups exist, and the school accepts that unsynced local work may not be recoverable after device loss.
- **School-controlled encrypted export:** an independently encrypted backup can be moved to school-controlled storage, with the recovery secret kept separately under a documented access procedure. The export/import process, secret rotation, custody and restore must be tested. Do not put the recovery secret in the same folder, phone or backup as the encrypted database.
- **No approved recovery model:** do not enable whole-database encryption for real school data yet. Continue with synthetic data only.

A forgotten recovery secret cannot be recreated by the app developer. The recovery secret must not be silently escrowed to a personal account. Define who can access it, how access is audited, how it is rotated, and what happens when the responsible staff member leaves.

## Migration state machine

Implement migration as a separately reviewed service, not inside ordinary app startup. A durable journal outside the database file must record the migration identifier, source schema version, target encryption format and current phase. The journal must never contain the key itself.

Recommended phases:

1. **Preflight:** acquire an exclusive app-level migration lock; block new database writes and sync; check database health; record pending operation IDs and draft counts; confirm sufficient free disk space for both source and target.
2. **Quiesce:** checkpoint the SQLite WAL and verify that no busy frames remain; close every database connection; ensure no code can reopen the source while export is underway. Handle or reject unexpected WAL/SHM sidecars explicitly.
3. **Prepare key:** create or retrieve the protected key and prove that it can be read back before writing the encrypted target. Do not overwrite an existing key on a retry.
4. **Export to a temporary file:** create the SQLCipher database at a temporary path on the same app-private filesystem as the final database. Keep the original source untouched.
5. **Verify before promotion:** open the temporary database with the protected key; compare schema version, tables, indexes and all row values (not only row counts); compare pending operation IDs, draft payloads, metadata, constraints and foreign-key results; run integrity checks; verify the original is unchanged.
6. **Promote atomically:** after verification, use a same-filesystem atomic file operation and a durable journal so the app can distinguish the valid source, verified temporary target and committed encrypted target after a crash. Do not assume a multi-file rename is atomic.
7. **Reopen and smoke-test:** open the final path through the production SQLCipher driver, query expected records, and verify that write/read transactions work. Confirm the app never opens the source through ordinary SQLite after the encryption flag is committed.
8. **Finalize:** only after a successful reopen and an agreed rollback window, remove obsolete plaintext copies and sidecars as safely as the platform permits. Record the result without logging personal data or key material.

The exact recovery actions for every journal phase must be specified and tested before shipping. At no phase may a retry overwrite the only valid copy.

## WAL, sidecars and file handling

SQLite WAL mode may place committed or uncheckpointed pages in a `-wal` file, with shared-memory state in a `-shm` file. Copying only the main database file while the app is live can omit committed data. The migration must quiesce the database, checkpoint, close all connections, and account for sidecars before copying or exporting.

The encrypted target must be tested with WAL enabled as used by the production driver. Verify that data in the encrypted database and any generated sidecars is protected. Test a full restart after promotion and test interrupted writes. Do not rely on a successful single export test as proof of WAL safety.

File replacement must be on the same filesystem if atomic rename is relied upon. The migration journal must cover crashes before and after each rename. A cleanup failure must not cause the app to recreate a blank plaintext database.

Flash storage may retain old physical pages because wear levelling prevents a reliable forensic secure-delete guarantee. Keep files inside the app-private sandbox, minimize the lifetime of plaintext temporary files, exclude sensitive database files from uncontrolled platform/cloud backups until the backup model is approved, and document this limitation honestly.

## Required test matrix

The production migration PR must include automated tests for all of the following:

- **Complete data equivalence:** every table, column and row value; indexes; constraints; metadata; schema version; all pending outbox operation IDs; attendance, fee and result drafts; separately encrypted admission drafts.
- **Database correctness:** SQLCipher integrity check, foreign-key check, expected application queries, insert/update/delete transaction, reopen after process restart, wrong-key rejection, ordinary-SQLite rejection.
- **WAL behavior:** committed but not yet checkpointed writes, open/close cycles, sidecar creation, checkpoint failure and retry.
- **Crash injection:** terminate the process before export, during export, after export but before verification, after verification but before promotion, between promotion steps, after promotion but before journal completion, and during cleanup. Every restart must recover either the intact source or the fully verified encrypted target.
- **Storage limits:** insufficient space, read-only filesystem, failed rename, partial target file and permission error. No case may silently replace the source with an empty database.
- **Upgrade behavior:** upgrade from each supported existing schema version and then from one encrypted app release to the next. Preserve package ID, signing key and database path.
- **Key lifecycle:** first creation, app restart, key read failure, device lock/secure-lock changes where relevant, app-data restore, device replacement, recovery import, key rotation and lost-device response.
- **Physical devices:** at least one supported lower-end Android device and a current Android device. Emulator success alone is insufficient.
- **Backup/restore:** export, move to approved storage, restore to a clean install or replacement device, decrypt with the approved recovery process, verify all data, then rotate/revoke credentials as required.

Test with synthetic records only. Add a regression test that counts and validates every pending operation before and after migration, and prove that no outbox item is duplicated, lost or marked synced without server confirmation.

## Backup and restore policy

An encrypted database backup is not recoverable unless its key is recoverable. A device-bound key and a copied encrypted database are not a complete backup plan. Keep the database and recovery secret separate. The restore runbook must identify the authorized operator, the target device, the source backup, the recovery secret location, how the restored data is validated, and how access is audited.

Do not assume Android cloud backup will preserve a usable Keystore key on a different phone. Decide explicitly which database files and secure-storage entries are excluded from, or included in, every backup path. Verify the actual behavior on devices rather than relying only on manifest configuration.

## CI source-level release backstop

The manual signed-release workflow runs `mobile/scripts/verify_local_database_encryption.py`
before it reads the protected release gates. Routine CI unit-tests this guard. It rejects the
standard plaintext `sqflite` production import and requires a SQLCipher driver/dependency,
an encryption key passed to the production database open call, and a visible secure-storage
key read.

This check intentionally fails against the current production database implementation. It is
not a claim that SQLCipher is enabled, and it cannot replace runtime verification, complete
data-equivalence tests, crash/WAL testing, physical-device upgrade testing, recovery rehearsals
or school approval. A source-level check alone can be fooled by incorrect runtime wiring; the
evidence listed above remains mandatory.

## Release gate

Whole-database encryption can be marked production-ready only when all of these are true:

- the key and recovery model is approved by the school;
- full row-value equivalence and all migration crash tests pass;
- WAL/SHM handling is proven;
- real-device upgrade and restart tests pass;
- backup and restore are rehearsed successfully on a replacement device;
- lost-device, staff departure, key rotation and recovery procedures are approved;
- the production app fails closed on key/database errors and cannot fall back to plaintext;
- the permanent Android signing key and update path are verified;
- the school has approved real-data processing.

Until then, complete SQLite encryption remains a release blocker. Do not enter real student, guardian, staff, fee, attendance or results data in this preview.
