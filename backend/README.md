# Backend service

This folder contains the first trusted API implementation, PostgreSQL schema and synthetic checks.

## API implemented

The Node.js 22 + TypeScript service is in `src/`.

- `GET /health`: process health.
- `GET /ready`: database readiness.
- `GET /v1/me`: authenticated account and active school memberships.
- `GET /v1/schools/{schoolId}/classes`: classes visible to the authenticated school member.
- `GET /v1/schools/{schoolId}/students`: authorized, paginated student records; supports `classId`, `cursor` and `limit`.
- `POST /v1/schools/{schoolId}/students`: registers a student for school administrators only; the server enforces school scope and rejects duplicate admission numbers.
- `GET /v1/schools/{schoolId}/attendance?date=YYYY-MM-DD`: reads attendance for one date with cursor pagination (up to 200 records per page); row-level security limits teachers to assigned classes and guardians to verified children.
- `GET /v1/schools/{schoolId}/fees/invoices`: lists invoices and calculates amount paid and outstanding balance for school administrators and verified guardians; guardians see only issued invoices for linked children.
- `POST /v1/schools/{schoolId}/fees/invoices`: lets school administrators issue a GHS invoice for a student, academic year and term belonging to that school; creator and school identity are derived from the authenticated request.
- `POST /v1/schools/{schoolId}/fees/payments/sync`: records one manual payment per request for school administrators, derives the staff identity from the session, and returns the original receipt on an identical retry.
- `POST /v1/schools/{schoolId}/attendance/sync`: validates and submits up to 200 offline attendance operations with server-derived actor identity, class assignment checks, idempotency receipts and per-operation outcomes.

Authentication validates bearer JWTs against a configured JWKS endpoint, issuer and audience. The API takes the identity subject from the validated token, resolves it to an internal account, and establishes a transaction-scoped PostgreSQL role and user context. It never accepts a user ID from the request as identity.

## Required runtime configuration

- `DATABASE_URL`: PostgreSQL connection string stored as a secret.
- `DB_SSL`: verified database TLS is enabled by default; set `DB_SSL=false` only for local disposable development databases.
- `AUTH_JWKS_URL`: identity provider's public JWKS endpoint.
- `AUTH_ISSUER`: exact expected token issuer.
- `AUTH_AUDIENCE`: expected token audience.
- `PORT`: optional HTTP port (default 8080).
- `DB_POOL_SIZE`: optional connection pool size (default 5).

No identity provider, production database, hosting service or credentials have been selected or deployed. Before the API can authenticate a real user, the school must approve an identity provider and each account's verified provider subject must be provisioned into `user_accounts.identity_subject`.

## Database migrations

- `db/migrations/0001_core_school_schema.sql` creates schools, accounts, memberships, academic years, terms, classes, subjects, students, staff profiles, teaching assignments, guardian links and audit events.
- `db/migrations/0002_row_level_security.sql` adds PostgreSQL row-level policies and the trusted API role. It also provides the internal identity-subject resolver used only after JWT verification.
- `db/migrations/0003_sync_operation_receipts.sql` adds append-only operation receipts for offline sync operations.
- `db/migrations/0004_attendance_records.sql` adds dated student-class enrollment history and daily attendance with role-based row security. Historical attendance remains attached to the class the student attended even after promotion.
- `db/migrations/0005_fee_records.sql` adds GHS-denominated invoices and append-only manual payment records. School admins manage financial entries; verified guardians can read only their linked children's invoices and payments; teachers cannot see fee records. Amounts are integer pesewas.
- `db/migrations/0006_fee_payment_balance_guard.sql` locks each invoice during payment insertion and rejects payments that exceed its remaining balance, including concurrent attempts.
- `db/migrations/0007_fee_invoice_update_guard.sql` prevents reducing an invoice below payments already received, reassigning a paid invoice to another student/school, or moving a paid invoice out of issued status.
- `db/migrations/0011_guardian_directory.sql` exposes only active guardian IDs and display names to school administrators through a school-scoped SECURITY DEFINER function; direct user-account RLS remains self-only.
- `db/migrations/0012_guardian_link_requests.sql` stores private parent child-link requests, enforces school/guardian scope and 30-day expiry, and audits administrator decisions.
- `db/migrations/0013_guardian_contact_requests.sql` stores private parent-to-school contact requests and administrator replies with school/guardian RLS; it does not send SMS or use a paid messaging provider.
- `openapi.yaml` describes the provider-neutral HTTPS contract.

The deployment database login must be explicitly granted membership in `school_app_api`. It must not own protected tables, be a superuser, or have `BYPASSRLS`. The API uses `SET LOCAL ROLE school_app_api` and sets `app.user_id` only from the verified token subject, inside the same transaction. The mobile app must never receive database credentials.

## Request rate limiting

The API applies a process-local fixed-window limit of 600 authenticated requests per account per 60 seconds. The limit is keyed only by the verified identity subject, not a client-supplied user ID, and returns HTTP 429 with a `Retry-After` header when exceeded. Tracked account windows are bounded in memory. Health and readiness probes are exempt.

This is defense in depth for a single API process, not a distributed production rate limiter. A production deployment with multiple instances must also enforce shared limits at its trusted API gateway or reverse proxy. It does not replace abuse monitoring, authentication controls or provider-side login throttling.

## Automated checks

GitHub Actions runs Flutter checks, TypeScript type checks, API route tests, OpenAPI YAML validation, and PostgreSQL 16 migration/security tests using synthetic records only.

## Not yet implemented

- No live identity provider or account invitation/provisioning flow.
- No production hosting, database, backups or restore procedure.
- Attendance sync is implemented, but it still needs a production identity provider, deployment, monitoring and real-device offline-to-online integration tests.
- Fee invoice and payment database tables, role policies, balance calculation, invoice creation API, manual payment API and idempotent receipt identifiers are implemented. The Android fee screens/local offline payment queue, receipt PDF/print layout, reconciliation and reversal/refund workflow are not implemented yet.
- Results API endpoints support staff draft entry/update and publication; guardians can read only published results for a selected, verified linked child. Result entry is restricted by school, class, subject and teacher assignment.
- Parent-to-school contact requests and administrator replies are implemented as a basic in-app request/inbox workflow. This is not live chat, does not notify parents outside the app, and does not send SMS. Broader threaded messaging and staff-management workflows are not yet complete. The current staff directory and teaching-assignment endpoints are foundational administration features, not a full HR module.
- No production rate limiting, monitoring, incident response or independent security review.

Do not load real school/student data until the school approves hosting and identity arrangements, the trusted API is deployed with secrets configured, and a security review and backup/restore test are completed. No paid service is activated by this repository.


### JWT validation requirements and revocation limitation

The API JWT verifier accepts only RS256 or ES256 signatures and requires signed `exp`, `iat`, and `sub` claims, alongside the configured exact issuer and audience. Access tokens are rejected when their issued-at time is more than 15 minutes old. Tokens with an empty, whitespace-only, or overlong subject are rejected. The configured JWKS and issuer URLs must use HTTPS.

Important: validating a signed JWT locally does not by itself provide immediate per-device revocation. A provider may revoke its refresh session while an already-issued access JWT remains usable until expiry. Production must therefore use short-lived access tokens and a provider/API revocation strategy appropriate to the chosen identity service (for example, introspection or a server-side session/denylist check where supported). Do not claim immediate logout or lost-device revocation until that check is implemented and tested. The current API has no login, refresh-token rotation, logout-revocation or session-management endpoint.


## Fee-record safety notes

The fee schema stores amounts as integer pesewas to avoid floating-point currency errors and currently supports GHS only. Payment records are append-only for the API role; corrections should use a reviewed reversal/refund workflow rather than editing or deleting a receipt. The database currently enforces tenant, student, invoice, term/year and role boundaries, and a database trigger locks each invoice while checking the remaining balance before a payment is inserted. The future payment API must still return clear balance errors, use idempotent operation IDs, generate receipt numbers safely, and record audit events. The database lock protects against two simultaneous payment attempts exceeding the invoice total. A separate invoice-update trigger prevents later edits from making a paid invoice inconsistent with its payment history. The current schema is for manual cash/bank/MoMo reference entry only: it does not connect to or move money through a payment gateway.


## Fee API behavior

The invoice list returns integer pesewa values as decimal strings to avoid JavaScript number precision issues. The outstanding balance is calculated from append-only payment rows. Verified guardians are limited by database row-level security to their linked children; school administrators can view the school's invoices. Only school administrators can issue invoices and record payments. Invoice numbers use a generated UUID suffix so separate devices do not need a shared paid numbering service. Each payment operation uses a UUID, a server-derived receiving user, an append-only idempotency receipt and a deterministic receipt number (`RCPT-` plus the operation UUID). An identical retry returns the original payment ID and receipt number instead of inserting a second payment. The database trigger remains the final authority on the invoice balance. A manually entered MoMo reference is a note only; the API does not verify or move funds.


## Guardian relationship verification

`GET /v1/schools/{schoolId}/guardians/directory` supplies the administrator with active guardian accounts from that school only. It returns IDs and display names, not email addresses or unrelated account details. The database function checks the caller's active school-admin role and does not widen direct account-table access.

Only school administrators can create pending guardian-to-student links and verify or reject them. A pending link grants no access. Verification records the authenticated administrator and server timestamp, and creation/decisions are audited. The guardian and student must already exist as members/records in the same school. No automatic matching by name is used.


## Parent-initiated child-link requests

Authenticated guardian accounts can submit a request with the learner's admission number and full name:

- `POST /v1/schools/{schoolId}/guardians/link-requests`
- `GET /v1/schools/{schoolId}/guardians/link-requests`

The create endpoint returns a generic receipt and does not search for or disclose a matching student record. Requests expire after 30 days. Guardians can see only their own request statuses. School administrators can see the pending queue for their school and review a request with:

- `PATCH /v1/schools/{schoolId}/guardians/link-requests/{requestId}`

Approval matches both the admission number and normalized learner name against an active student in the same school, creates the verified guardian-student link, and records an audit event. Rejection does not create a link. No email/SMS provider or paid messaging service is required.


## Production container build

The API now has a multi-stage Node.js 22 container definition:

```sh
cd backend
docker build -t lion-of-judah-school-connect-api:release .
```

The image runs as the unprivileged `node` user, exposes the API port (8080 by default), and has a readiness health check. It includes the migration runner and numbered schema migrations. CI builds this image as part of the backend checks.

## Database migration runner

Use the migration-owner connection only for a controlled deployment operation:

```sh
cd backend
MIGRATION_DATABASE_URL='postgresql://DB_OWNER:...@DB_HOST:5432/SCHOOL_DATABASE' \
MIGRATION_DB_SSL=true npm run migrate
```

The runner takes a PostgreSQL advisory lock, requires a complete `0001`–`NNNN` sequence, records each applied filename in `public.schema_migrations`, and wraps every migration in its own transaction. A failed migration is rolled back. It refuses to silently baseline an existing `public.schools` table with no migration ledger.

Run `npm run test:migrations` for the migration-wrapper tests. The PostgreSQL CI job also runs the full migration chain twice against a fresh disposable database and verifies idempotency.

## First school administrator and account provisioning

The controlled operator scripts are under `db/bootstrap/`:

- `first-school-admin.sql`: one-time creation of the school, first administrator account mapping, active `school_admin` membership, and audit event.
- `provision-school-member.sql`: creates a later teacher, staff, or guardian account mapping and membership only when an existing active school administrator's Firebase UID approves it. Teacher/staff records also require a unique staff number.

These scripts require psql variables and a trusted database-owner connection. They do not create Firebase passwords or public registrations. A Firebase operator must create each person's individual Email/Password account, confirm the exact UID, and keep public sign-up disabled. Teachers still need explicit class/subject/year assignments after their account is provisioned.

See [Launch deployment and first-admin runbook](../docs/LAUNCH_DEPLOYMENT_AND_BOOTSTRAP_RUNBOOK.md). No production host, database, account, secret or real school data is configured by these repository changes.
