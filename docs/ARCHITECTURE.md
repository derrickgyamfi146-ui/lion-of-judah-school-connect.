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
