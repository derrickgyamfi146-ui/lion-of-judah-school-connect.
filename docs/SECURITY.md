# Security and Permissions

## Roles
platform_owner, school_admin, teacher, parent, student (optional).

## Mandatory authorization rules
- Every school-owned record has a non-null school_id.
- Every request checks authenticated identity, school membership, role and record-level permission.
- Parents are restricted to verified guardian-child relationships.
- Teachers are restricted to assigned classes/subjects and approved workflows.
- School administrators are restricted to their own school.
- Platform-owner access to student content is not a default permission.
- Never trust role or school ID supplied by a client without server-side verification.

## Sensitive actions
Audit marks changes, attendance edits, fee entries, parent-child linking, account/role changes, exports and deletion.

## Authentication
Use secure password hashing and session/token handling in the backend. Never store plaintext passwords. Provide recovery, session revocation and administrator-controlled suspension. A shared admin PIN is not an acceptable security boundary.

## Data protection
- Use synthetic test data until school authorizes real processing.
- Encrypt network traffic.
- Protect backups and restrict access.
- Define retention and deletion rules with the school.
- Avoid exposing sensitive student information in lock-screen notifications by default.
- Test authorization before launch.

## Production blocker
Do not deploy a public production database until tenant isolation, row-level authorization, backup restoration and account recovery have been tested.

## Android device-local data protection — release blocker

The current Android SQLite database (schema version 16) is **not encrypted as a complete database**. It contains cached student/guardian/fee/result data and queued attendance, fee and result operations. Student-registration draft payloads are separately AES-GCM encrypted, but this does not encrypt the rest of the SQLite database.

Until a complete encrypted-database migration is implemented and tested:
- Use synthetic data only; do not enter real student records, fees, marks, guardian details or staff personal information.
- Do not claim local records or offline caches are encrypted.
- Do not install this preview on shared school phones for real data.
- Do not fix this by deleting the existing database or requiring users to uninstall. Any migration must preserve the current database filename, Android application ID, signing identity, all tables, indexes, pending outbox operations and local drafts.
- Require a random key protected by Android secure storage, a verified migration/rollback process, crash/power-loss tests, backup and restore tests, and key-loss recovery planning before approval.

The isolated SQLCipher proof-of-concept has passed on an Android emulator (18 tests; PR #71, merged commit `82662d73c97c9768ee5641696c36e5712b2ac376`) and remains separate from the production app database driver and startup path. In addition to comparing the complete synthetic fixture across all 17 expected tables (one row per table), the proof compares three synthetic rows in each of five critical student, invoice, payment, result-draft and sync-outbox tables, including nulls, empty values, numbers and retry states. A separate SQLCipher WAL test confirms a known plaintext marker is absent from the WAL sidecar, a second SQLCipher reader can access the committed record, and the record survives a normal close/reopen. Synthetic secure-storage and file-promotion tests exercise a random 256-bit test key, simulated interruptions, rollback and key-unavailable recovery.

This is not proof of production key recovery, a live migration of an existing app database with WAL/SHM sidecars, real power loss or OEM filesystem behavior, physical-device upgrade, backup/restore to a replacement phone, or a school-approved recovery process. It does not change the production database driver or startup. The full requirements are in `docs/LOCAL_DATABASE_ENCRYPTION_MIGRATION.md`. Passing the proof-of-concept does **not** close this release gate. Do not treat it as production encryption.

See `docs/OFFLINE_STUDENT_RECORDS_DESIGN.md` for offline student-record requirements.
