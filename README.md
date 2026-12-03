# Lion of Judah School Connect

Offline-first school management and parent communication platform for Lion of Judah International School, Ghana.

**Current status: backend and attendance-sync foundation in development. Not production-ready.**

## Permanent project rules
- No AI dependency in the first release.
- No mandatory paid subscriptions, expiring trials, paid APIs or automatic billing.
- Core data entry and previously downloaded information must work offline.
- Administrator, teacher, parent/guardian and optional student roles.
- Enforce permissions on the server/database, not only in the interface.
- Parents can access only children verified and linked to their account.
- Every school-owned record is scoped to a school.
- Updates must preserve the existing Android installation and local data.
- Use synthetic student data until the school authorizes real data processing.

## Project documents
- docs/PROJECT_SPEC.md — complete product scope and delivery plan.
- docs/ARCHITECTURE.md — offline-first and synchronization design.
- docs/SECURITY.md — role permissions and security requirements.
- docs/AUTH_AND_ACCESS_CONTROL.md — account, membership, and authorization lifecycle.
- docs/FIREBASE_SETUP.md — Firebase email/password setup and security release gates.
- docs/API_CONTRACT.md — provider-neutral API, authorized snapshots, and offline sync contract.
- docs/BACKEND_DATABASE_SECURITY.md — school-scoped database model, RLS implementation and security tests.
- docs/SYNC_PROTOCOL.md — offline operation, retry, conflict and sync rules.
- backend/README.md — API endpoints, database migrations, runtime configuration and deployment prerequisites.
- mobile/pubspec.yaml and mobile/lib/main.dart — Flutter Android starter shell.

## Important hosting limitation
Open-source software can be used without software licence subscriptions. However, remote multi-device access requires internet and an available server. The school's computer must not be the only live server because electricity is unreliable and internet availability is unknown. The school computer can be assessed later for backup or local office use. Do not enter real student data or deploy a public production database until hosting, access controls, backups and school authorization have been verified.

## Development
The Android app is being developed with Flutter. The repository now contains:
- Local SQLite storage for school caches, attendance drafts and the sync outbox, with additive migrations.\n- Empty timetable, calendar, homework, communication, results and attendance sections that wait for school-approved records.
- A PostgreSQL school schema, row-level security policies and synthetic security tests.
- A Node.js/TypeScript API with JWT verification hooks, account/class/student reads, attendance history and offline attendance submission.
- An Android attendance sync coordinator that maps local outbox items to the API and preserves pending work on network or response failures.

A Firebase email/password adapter has been added on a separate draft branch, but it is not wired into the app and no Firebase project or production API is configured. Still outstanding: configure the Firebase Android app, provision approved accounts, deploy an approved database/API host, connect the app and attendance coordinator to the real token provider and connectivity trigger, wire attendance into main navigation, and complete security, backup/restore and real-device upgrade tests. No live server is deployed, and no real student data should be entered.

School-data preview sections intentionally start empty. Only school-approved records may be added; the app does not ship with fictional pupil, staff, timetable, homework, notice, attendance or results records.
