# Backend database

This folder contains the first PostgreSQL schema migration and synthetic integrity checks.

## Current migration

- `db/migrations/0001_core_school_schema.sql` creates schools, accounts, memberships, academic years, terms, classes, subjects, students, staff profiles, teaching assignments, guardian links and audit events.
- `db/migrations/0002_row_level_security.sql` adds fail-closed PostgreSQL row-level policies for the trusted API role.
- `db/migrations/0003_sync_operation_receipts.sql` adds append-only operation receipts so offline sync retries cannot silently create duplicate actions.
- `openapi.yaml` describes the first provider-neutral HTTPS API contract for account context, class/student reads and attendance sync. School admins manage records; teachers see assigned classes; guardians see only verified linked children. App-role deletes are intentionally not granted.
- Tenant-scoped composite foreign keys prevent cross-school class/year/student references.
- Role-scoped foreign keys require teacher assignments to belong to teacher memberships and guardian links to belong to guardian memberships.
- Admission numbers are unique inside each school.
- Guardian verification metadata must be complete and must identify a school-admin or staff membership.

## Automated checks

GitHub Actions starts a temporary PostgreSQL 16 service, applies all three migrations, and runs synthetic schema and row-security tests. The tests cover cross-school isolation, guardian visibility, duplicate operation IDs and denial of student deletion. The tests check cross-school isolation and guardian visibility. No real school or student information is used.

## Important security boundary

This migration is a schema foundation, not a production backend. It does not yet implement the HTTPS API, authentication provider, row-level security policies, server-side authorization, sync endpoints, backups or hosting. The Flutter app must never receive database credentials or connect directly to PostgreSQL. The API must authenticate the external session, derive the user ID itself, execute `SET LOCAL ROLE school_app_api`, and set `app.user_id` from that verified identity inside the same transaction. The API's login role must not own tables, be superuser, or have `BYPASSRLS`; it must not expose raw SQL or a route that lets a client choose `app.user_id`. Never trust a user ID supplied in a request body. Do not load real student data until the trusted API and authorization tests are implemented and independently reviewed.

The database service in CI is temporary and test-only. No hosting account, paid service or production database is created by these files.
