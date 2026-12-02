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

## Data minimization
Cache only what each role needs. Avoid unnecessary sensitive student data on shared devices. Provide logout, device revocation and local cache clearing.

## School class and student cache

SQLite schema version 3 adds:
- `cached_classes`: school-scoped class name, level, stream, academic year, active flag and update time.
- `cached_students`: school-scoped admission number, display name, class assignment, active status and update time.
- School cache replacement is transactional and scoped to one `school_id`; another school's cached records are not deleted.
- Incoming snapshots are validated for matching school IDs, duplicate IDs/admission numbers and student class assignments before any cached rows are replaced.
- Attendance roster queries include active students only.

The cache repository is not an authorization provider. It may be called only with a response already filtered by a trusted server after authentication and permission checks. Never populate it from user-entered school IDs or untrusted client-side role flags. The server must enforce tenant and record-level access independently.
