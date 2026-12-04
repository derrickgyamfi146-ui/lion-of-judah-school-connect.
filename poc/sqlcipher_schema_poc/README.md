# SQLCipher current LocalDatabase schema proof of concept

**Status: isolated Android experiment. It does not change the production app's database driver or startup path.**

This package depends on the production Flutter package by local path and opens the actual `LocalDatabase` implementation at schema version 16. It writes synthetic records to each current table and tests a SQLCipher export using a disposable test key.

## What the emulator tests check

The emulator suite completed with **18 tests passed** on 4 December 2026 (workflow run `47298237174`, PR #71 source tree, now merged into `main`).

- The current production schema is at version 16 and all 16 app tables (plus SQLite's `android_metadata` table) are present in the fixture.
- The schema-export test compares table/index definitions, row counts, user_version and every column value for the synthetic fixture across all 17 expected tables; it also checks the original plaintext source is unchanged.
- `PRAGMA integrity_check` returns `ok`; `foreign_key_check` returns no rows.
- Pending attendance and fee operations and encrypted-admission draft ciphertext remain present.
- A separate multi-row test inserts three synthetic rows in each of `cached_students`, `cached_fee_invoices`, `fee_payment_drafts`, `student_result_drafts` and `sync_outbox`. It compares nullable values, empty strings, numeric fields, operation states, receipts and retry metadata after SQLCipher export.
- A separate WAL-mode test writes a known synthetic marker while WAL is active, verifies the marker is not present in the WAL sidecar bytes, reads the committed row from a second read-only SQLCipher connection while the writer stays open, then closes/reopens and verifies the row and database integrity.
- Ordinary SQLite cannot query the encrypted export, and a wrong SQLCipher key is rejected.
- Additional tests cover 256-bit test-key storage in Android secure storage and a journaled same-directory file-promotion helper, including simulated interruption, rollback and key-unavailable recovery.

All records and keys in these tests are synthetic and disposable. The successful tests are evidence for schema export, representative multi-row value preservation, synthetic WAL sidecar confidentiality, and a simulated promotion state machine only.
## Explicitly not enabled in production

- No SQLCipher dependency is added to the real app's `pubspec.yaml`.
- No production startup, repository, database filename, Android manifest, backup rule, application ID or signing identity is changed.
- No existing phone database is migrated, overwritten or deleted.
- Do not add real learner, guardian, staff, fee, result or attendance details to this experiment.

The emulator tests are evidence for schema export, selected multi-row value preservation, a synthetic SQLCipher WAL sidecar check, test-key storage and a simulated file-promotion state machine only. The five-table multi-row corpus uses three synthetic records per table; it is not a complete broad corpus of all production data or every possible SQLite value/type combination. The WAL test does not exercise migration of an existing live app database while staff are using it, actual power loss, physical-device upgrades, OEM filesystem behavior, production Keystore recovery, or backup/restore to a replacement phone. It is not approval to activate SQLCipher in the app. A production migration still requires those tests plus school-approved key recovery and backup/restore.
