# Backend database

This folder contains the first PostgreSQL schema migration and synthetic integrity checks.

## Current migration

- `db/migrations/0001_core_school_schema.sql` creates schools, accounts, memberships, academic years, terms, classes, subjects, students, staff profiles, teaching assignments, guardian links and audit events.
- Tenant-scoped composite foreign keys prevent cross-school class/year/student references.
- Role-scoped foreign keys require teacher assignments to belong to teacher memberships and guardian links to belong to guardian memberships.
- Admission numbers are unique inside each school.
- Guardian verification metadata must be complete and must identify a school-admin or staff membership.

## Automated checks

GitHub Actions starts a temporary PostgreSQL 16 service, applies the migration, and runs synthetic integrity tests. No real school or student information is used.

## Important security boundary

This migration is a schema foundation, not a production backend. It does not yet implement the HTTPS API, authentication provider, row-level security policies, server-side authorization, sync endpoints, backups or hosting. The Flutter app must never receive database credentials or connect directly to PostgreSQL. Do not load real student data until the trusted API and authorization tests are implemented and independently reviewed.

The database service in CI is temporary and test-only. No hosting account, paid service or production database is created by these files.
