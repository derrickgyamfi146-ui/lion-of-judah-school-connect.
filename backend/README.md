# Backend service

This folder contains the first trusted API implementation, PostgreSQL schema and synthetic checks.

See [`DEPLOYMENT.md`](DEPLOYMENT.md) for the hardened Docker image, required environment, database migration order and host security checklist. The image is packaging only; no production host is configured.

## API implemented

The Node.js 22 + TypeScript service is in `src/`.

- `GET /health`: process health.
- `GET /ready`: database readiness.
- `GET /v1/me`: authenticated account and active school memberships.
- School-scoped class and student reads; administrator-only student registration.
- School-scoped attendance history and offline attendance submission with idempotency receipts.
- GHS fee invoice listing/creation and manual payment recording with balance guards and idempotent receipts.
- Guardian child-link requests, administrator verification and parent-to-school contact requests/replies.
- Foundational results, staff-directory and teaching-assignment endpoints; these do not constitute complete school administration modules.

Authentication validates bearer JWTs against a configured JWKS endpoint, issuer and audience. The API takes the identity subject from the validated token, resolves it to an internal account, and establishes a transaction-scoped PostgreSQL role and user context. It never accepts a user ID from the request as identity.

## Required runtime configuration

- `DATABASE_URL`: PostgreSQL connection string stored as a secret.
- `DB_SSL`: verified database TLS is enabled by default; set `DB_SSL=false` only for local disposable development databases.
- `AUTH_JWKS_URL`: identity provider's public JWKS endpoint.
- `AUTH_ISSUER`: exact expected token issuer.
- `AUTH_AUDIENCE`: expected token audience.
- `PORT`: optional HTTP port (default 8080).
- `DB_POOL_SIZE`: optional connection pool size (default 5).

The selected client identity provider is Firebase Authentication email/password, but no production API, database, hosting service or credentials have been deployed. Before the API can authenticate a real user, the school must approve the account and the verified Firebase UID must be provisioned into `user_accounts.identity_subject` and linked to an active school membership.

## Database migrations

The ordered SQL migrations under `db/migrations/` create the school directory, account/membership model, row-level security, sync receipts, attendance, fees, guardian workflows and academic-record archive support. CI applies the migration chain and runs PostgreSQL synthetic integrity/security tests.

The deployment database login must be explicitly granted membership in `school_app_api`. It must not own protected tables, be a superuser, or have `BYPASSRLS`. The API uses `SET LOCAL ROLE school_app_api` and sets `app.user_id` only from the verified token subject, inside the same transaction. The mobile app must never receive database credentials.

## Request rate limiting

The API applies process-local fixed-window limits: a general authenticated-account limit and a stricter guardian child-link submission limit. These protect a single process only. A production deployment with multiple instances must also enforce shared limits at its trusted API gateway or reverse proxy. This is not a substitute for abuse monitoring or provider-side login throttling.

## Automated checks

GitHub Actions runs Flutter checks, TypeScript type checks, API route tests, OpenAPI YAML validation, and PostgreSQL migration/security tests using synthetic records only. A passing debug build does not establish production readiness.

## Not yet implemented or not production-verified

- No production hosting, database, backups or tested restore procedure.
- A one-time, trusted operator CLI provisions the first school and school administrator; it rejects runtime API credentials and non-empty databases. PostgreSQL CI exercises a successful run, rollback safeguards and a rejected second run. It has not been run against production because no production database exists.
- No complete staff/guardian invitation lifecycle, routine account provisioning or session-revocation workflow.
- No production monitoring, incident response, distributed rate limiting or independent security review.
- Attendance sync still needs production connectivity integration and real-device offline-to-online tests.
- Fee invoice/payment backend support exists, but Android fee screens, receipt PDF/print layout, reconciliation and reversal/refund workflow are not complete.
- Results endpoints are foundational; full teacher entry, review and publication flows require end-to-end acceptance tests.
- Parent contact is an in-app request/inbox workflow; it does not send SMS or provide external notifications.
- Staff directory and teaching-assignment endpoints are foundational, not a complete HR module.
- Manual cash/bank/MoMo references are records only. The API does not verify or move money through a payment gateway.

## First administrator provisioning

See `docs/INITIAL_ADMIN_BOOTSTRAP.md`. The command is `npm run bootstrap:initial-admin`; it requires a separate database-owner/operator connection, a school-approved Firebase UID, explicit confirmation, an empty database and TLS. It is not an HTTP endpoint, must never use the mobile/API runtime database credentials, and must not be run against production until the school authorizes the administrator and hosting.

## JWT validation and revocation

The JWT verifier requires signed `exp`, `iat` and `sub` claims, validates the configured exact issuer and audience, accepts RS256 or ES256 signatures, and limits token age to **one hour** (`maxTokenAge: "1h"` in `src/auth.ts`). The JWKS and issuer URLs must use HTTPS.

A locally validated JWT does not provide immediate per-device revocation. An already-issued access token may remain usable until expiry even after a provider refresh session is revoked. Do not claim immediate logout or lost-device revocation until a server-side session/denylist or provider revocation check is implemented and tested. The current API has no login, refresh-token rotation, logout-revocation or session-management endpoint.

## Fee-record safety

Amounts are integer pesewas to avoid floating-point currency errors. The schema supports GHS and manual cash/bank/MoMo reference entry only. Payment records are append-only for the API role; corrections require a reviewed reversal/refund workflow. Database guards prevent overpayment, including concurrent attempts, and identical retries return the original receipt. A manually entered MoMo reference is a note only; it does not verify or move funds.

## Release rule

Do not load real school/student data until the school approves hosting and identity arrangements, the trusted API is deployed with secrets configured, authorization tests pass against the real server, and backup/restore and device-loss procedures are tested. No paid service is activated by this repository, and no unlimited free hosting is promised.
