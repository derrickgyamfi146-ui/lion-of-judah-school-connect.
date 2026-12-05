# Lion of Judah School Connect

Offline-first school management and parent communication platform for Lion of Judah International School, Ghana.

**Current status: Supabase source migration in progress; not production-ready and not launchable for real school data.** The Android identity adapter and provisioning code have been changed, but a verified production build, API and database are not deployed.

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
- `docs/PROJECT_SPEC.md` — complete product scope and delivery plan.
- `docs/ARCHITECTURE.md` — offline-first and synchronization design.
- `docs/SECURITY.md` — role permissions and security requirements.
- `docs/LOCAL_DATABASE_ENCRYPTION_MIGRATION.md` — SQLCipher evidence, key recovery, crash-safe migration and encryption release gates.
- `docs/ANDROID_SECURE_STORAGE_KEY_BACKUP_REVIEW.md` — Android Keystore, secure-preference backup and lost-device risks.
- `docs/VOICE_ASSISTANCE.md` — parent/staff voice dictation and read-aloud, supported-language checks, microphone permission and the distinction between dictated text and audio notes.
- `docs/ANDROID_DATABASE_PROMOTION_RECOVERY_POC.md` — emulator-tested file-promotion recovery proof and remaining production requirements.
- `docs/AUTH_AND_ACCESS_CONTROL.md` — account, membership, and authorization lifecycle.
- `docs/SUPABASE_MIGRATION.md` — Firebase email/password setup and security release gates.
- `docs/INITIAL_ADMIN_BOOTSTRAP.md` — safe, one-time first school administrator setup.
- `docs/API_CONTRACT.md` — provider-neutral API, authorized snapshots, and offline sync contract.
- `docs/BACKEND_DATABASE_SECURITY.md` — school-scoped database model, RLS implementation and security tests.
- `docs/SYNC_PROTOCOL.md` — offline operation, retry, conflict and sync rules.
- `backend/README.md` — API endpoints, database migrations, runtime configuration and deployment prerequisites.
- `backend/DEPLOYMENT.md` — container build and secure deployment requirements.
- `docs/HOSTING_EVALUATION_2026-12-04.md` — current no-fixed-cost hosting candidate, quotas, technical work and approval gates.
- `mobile/pubspec.yaml` and `mobile/lib/main.dart` — Flutter Android application entry point.

## Important hosting limitation
Open-source software can be used without software licence subscriptions. However, remote multi-device access requires internet and an available server. The school's computer must not be the only live server because electricity is unreliable and internet availability is unknown. The school computer can be assessed later for backup or local office use. Do not enter real student data or deploy a public production database until hosting, access controls, backups and school authorization have been verified.

## Recently completed code milestone

The school-managed invitation workflow is merged into `main` (PR #99); its provider-specific sign-up and email-verification flow is being adapted for Supabase. A school administrator can issue a one-time seven-day invitation for an approved teacher, parent/guardian or staff member, review invitation history, and revoke a pending code. Only the SHA-256 hash is stored. The invitee creates or signs in to Supabase Auth, verifies the email in the Android flow, then redeems the code; the backend assigns only the role already approved in the invitation. Guardian-child verification and teacher class assignments remain separate school workflows.

The earlier Firebase-based CI checks passed before the provider migration. The Supabase migration changes still require a fresh Flutter analysis/test run, backend typecheck/test run and Android build. No production API/database or live Supabase Auth accounts have been deployed.

## Development status
The repository contains:
- Local SQLite storage for school caches, attendance drafts and the sync outbox, with additive migrations.
- Empty timetable, calendar, homework, communication, results and attendance sections that wait for school-approved records.
- A PostgreSQL school schema, row-level security policies and synthetic security tests.
- A Node.js/TypeScript API with JWT verification, account/class/student reads, attendance, fee, guardian-contact and other foundational endpoints.
- Supabase email/password identity integration in the Android app. Supabase initializes only when a valid HTTPS `SCHOOL_API_BASE_URL` is supplied at build time.
- Optional phone-native voice dictation and read-aloud controls in parent contact, the school inbox, announcements and homework. Dictation is inserted as editable text and the user reviews it before sending; there is no always-listening microphone, audio upload or stored voice-note feature. Twi is enabled only when the phone exposes a matching speech/TTS locale.
- An Android attendance sync coordinator with a manual sync action and role-scoped foreground retry for already-saved attendance (teacher/school-admin) and fee payments (school-admin). Retries start after verified sign-in/session restoration, network return or app resume; no Android background sync is promised while the app is closed. Production API deployment and real-device offline-to-online tests remain outstanding.
- An isolated SQLCipher Android-emulator proof-of-concept for the version-16 local schema. The 18-test suite now covers schema export, multi-row preservation in key tables, encrypted WAL sidecar contents, wrong-key/plain-SQLite rejection, test-key storage and simulated crash/key-loss recovery. It does not activate production encryption or prove a live-device migration, physical-device recovery or school-approved key recovery.

## Launch blockers
1. Select and approve a continuously available HTTPS API and PostgreSQL host that meets the school's no-paid-service requirement. No unlimited or permanent free hosting is promised.
2. Deploy the API and database with TLS, restricted database credentials, migrations, shared production rate limiting, monitoring and protected secrets.
3. Deploy the schema, create the school-approved administrator's Supabase Auth account, and run the one-time trusted operator CLI with that account's user UUID. The CLI is implemented and CI-tested, but has not been run because no production database exists. There is no public bootstrap endpoint.
4. Configure the real API URL, provision approved accounts, and test role restrictions, tenant isolation, account disablement and session-revocation limitations against the deployed service.
5. Complete tested backup and restore, data-retention and school authorization procedures before real learner data is entered.
6. Complete real-device attendance sync/upgrade tests, fee reconciliation, results workflow, and staff administration. Foreground retry is role-limited and only operates on already-saved work; Android background execution while the app is closed is not enabled.
7. Produce and verify a release-signed APK using the preserved Android application ID and signing key. CI currently builds a debug APK; that is not a Play Store or production release.
   The signed-release workflow also requires explicit repository variables confirming full local-database encryption, a tested backup/restore procedure, and school approval before it will publish.
8. Complete whole-database encryption. The isolated SQLCipher proof now passes 18 Android-emulator tests, including selected multi-row and synthetic WAL checks, but live production-database migration, power-loss and OEM filesystem behavior, physical-device upgrades, school-approved key recovery and backup/restore remain unproven. The current version-16 cache/outbox database is plaintext except separately AES-GCM-encrypted student-registration draft payloads; real student data must not be entered yet.
9. Complete user-facing invitations, account suspension/revocation and role-change workflows. The operator CLI for additional teacher/guardian/staff mappings is limited, records a school-approval reference, and does not replace those workflows.

School-data preview sections intentionally start empty. Only school-approved records may be added; the app does not ship with fictional pupil, staff, timetable, homework, notice, attendance or results records. No live server is deployed, and no real student data should be entered.
