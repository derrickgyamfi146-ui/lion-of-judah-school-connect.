# Offline-first Architecture

## Client
Flutter Android app with:
- Presentation layer: role-specific screens and accessible parent mode.
- Application layer: permission-aware workflows.
- Local persistence: SQLite database and versioned migrations.
- Sync layer: retryable outbox/inbox protocol.
- Remote API boundary: replaceable provider implementation; UI must not depend on a specific cloud vendor.

## Why the school computer is not the primary server
The school reports unreliable electricity and unknown internet availability. A server that loses power cannot serve remote parents. The computer may later be assessed for backup or school-office use, but it must not be a single point of failure.

## Sync operation contract
Each offline change should carry:
- operation_id (UUID, unique)
- school_id
- actor_user_id
- entity_type and entity_id
- operation_type and payload
- created_at_device
- schema_version
- sync_state: pending, synced, failed or conflict

Server re-authorizes every operation. Repeated operation IDs are idempotent. Server timestamps are authoritative for shared ordering. Conflicts in marks, fees and identity records require explicit resolution; never blindly apply last-write-wins.

## Hosting decision
Before remote sync is enabled, inspect the school's computer OS, RAM, disk health, internet provider/upload speed, router, remote reachability, backup power, physical security and who will maintain it. If these are inadequate, a separately approved host is required. There is no way to guarantee continuous remote Ghana-wide access without an available host and connectivity.

## Optional Cloudflare Worker deployment adapter

The repository includes an optional Worker entry point under `backend/worker/` and a Hyperdrive-backed PostgreSQL adapter. It reuses the existing Node HTTP API routes and Firebase JWT verifier. Each request creates a `pg.Client`, starts a transaction, sets the restricted `school_app_api` role, resolves the verified Firebase subject to an internal user, sets the transaction-local `app.user_id`, and commits or rolls back. Hyperdrive owns the underlying connection pool.

This adapter passed CI type-checking, synthetic transaction/identity tests, and a Wrangler dry-run bundle. It is not a production service: no Cloudflare or Neon resources, binding IDs, secrets, DNS or deployment have been configured. The existing Node/Docker backend remains the only built and smoke-tested service path.

The evaluated Workers Free + Neon Free combination has important limits. Workers Free has a 10 ms CPU allowance per request; Firebase JWT verification and larger attendance/payment payloads must be profiled against that limit. Neon Free scales to zero after inactivity and has small compute, storage, transfer and restore allowances. Any pilot also needs shared edge rate limits, a dedicated restricted database login, independently encrypted backups and an owner-approved region/recovery procedure. Do not enter real school data in the optional Worker path until all of these gates and the whole-device encryption gate pass.

## Data minimization
Cache only what each role needs. Avoid unnecessary sensitive student data on shared devices. Provide logout, device revocation and local cache clearing.

## School class and student cache

SQLite schema version 5 adds:
- `cached_classes`: school-scoped class name, level, stream, academic year, active flag and update time.
- `cached_students`: school-scoped admission number, display name, class assignment, active status and update time.
- School cache replacement is transactional and scoped to one `school_id`; another school's cached records are not deleted.
- Incoming snapshots are validated for matching school IDs, duplicate IDs/admission numbers and student class assignments before any cached rows are replaced.
- Attendance roster queries include active students only.

The cache repository is not an authorization provider. It may be called only with a response already filtered by a trusted server after authentication and permission checks. Never populate it from user-entered school IDs or untrusted client-side role flags. The server must enforce tenant and record-level access independently.


## Attendance sync implementation status

The repository now includes:
- PostgreSQL daily attendance records with school/class/student integrity and row-level policies.
- A trusted API route for attendance history and batched attendance submission.
- Idempotency receipts and per-operation accepted, rejected or conflict outcomes.
- An Android `AttendanceSyncCoordinator` that reads pending attendance operations from SQLite, obtains a bearer token through an injected provider, posts a bounded batch over HTTPS and updates local sync states only after a complete, valid server response.
- A local `server_record_id` field added through an additive SQLite migration; existing drafts and outbox rows are preserved.

The coordinator is connected through the authenticated app to the Firebase ID-token provider. The selected class screen retains a **Sync saved attendance** action for an explicit teacher-initiated retry. In addition, the authenticated app starts a role-scoped foreground retry coordinator after a verified session is restored or the user signs in. It retries already-saved attendance for teachers and school administrators when a network interface returns or the app resumes. Connectivity is only a hint; the API request remains authoritative, and failures leave the operation pending. This is not Android background work: nothing is promised while the app is closed or force-stopped, and parent, general-staff, student and platform-owner sessions do not trigger attendance sync. Each manual batch remains bounded to 200 operations, and the UI reports accepted, rejected and conflicting outcomes.

No production API URL or server is deployed, so these sync paths are not yet usable against a live school service. Real-device tests against the deployed server, retry/duplication checks, authorization-revocation tests and app-upgrade tests remain required. Do not enter real student data until hosting, server permissions, database backup/restore and full local-database encryption have been reviewed and tested.


## Offline fee records

The Android local database stores an authorized cache of issued fee invoices and pending manual payment drafts. The fee-management screen allows a school administrator to record payments and explicitly retry pending payments. A payment draft and its generic sync-outbox operation are written in one SQLite transaction. The client checks the last cached invoice balance and reserves the sum of locally pending drafts to reduce accidental over-entry while offline. This is only a convenience check: the server revalidates the authenticated school administrator, invoice status, operation ID and authoritative remaining balance before accepting the payment. The foreground retry coordinator also retries already-saved fee payments only for school-administrator sessions after verified sign-in/session restoration, connectivity return or app resume. A confirmed server receipt is stored locally and triggers an invoice-cache refresh; failed, rejected, or conflicting work remains available for review and no receipt is fabricated. No Android background scheduler runs when the app is closed or force-stopped.


## Empty school-data sections

The timetable, calendar, homework, communication and results screens display empty states until Lion of Judah provides and approves the real records. The screens do not seed sample classes, teachers, dates, assignments, messages, pupils, marks or grades.

Legacy local preview tables remain isolated from school-scoped caches and the synchronization outbox. SQLite schema version 15 removed only the exact built-in example rows previously inserted by older app versions; it does not clear unrelated local records or user-created drafts. Schema version 16 added a separately AES-GCM-encrypted student-registration draft table. No new example rows are inserted. The rest of the local SQLite database is still not encrypted as a whole; see the database-encryption release plan before using real student data.

Live records require authenticated school-scoped APIs, verified guardian/student links, role-based server authorization and an approved synchronization process. Never treat local preview data as an official school record.

## Homework preview persistence

SQLite schema version 13 adds `preview_homework_assignments` for fictional homework examples and local preview edits. Assignment completion changes and new preview assignments survive app restarts. This table has no school or user identity, is not an authorized school cache, and is never written to the synchronization outbox. Do not enter real student assignments here. Live homework requires authenticated, school-scoped API responses and server-side role checks.


## Communication preview persistence

SQLite schema version 14 adds `preview_communication_items` for fictional bilingual school notices and locally saved message drafts. English and Twi text can be viewed, and a draft can be saved for later review. The preview does not send messages, record voice, contact guardians or represent an official school announcement. Rows have no school/user identity and are never added to the sync outbox. Real communication requires approved accounts, verified guardian links, server-side permissions and a deployed service.


## Guardian results report preview

The Results home module opens a sample guardian report-card preview with a term selector, subject marks, grade bands and an overall average. Every displayed student identity and mark is fictional and visibly labelled as demo content. The preview does not read, store, publish or send student results. In the live system, guardians must be linked to a student by an authorized school process and may see only results published by authorized teachers.
