# Backend Database Schema and Tenant-Security Blueprint

Status: reviewed design blueprint, not an applied database migration. No database is deployed. Use fictional data only. The SQL examples below target PostgreSQL and must be adapted and tested in a disposable database before production.

## 1. Database boundary

The Flutter app must never connect directly to PostgreSQL and must never receive a database password, privileged API key, or service-role secret. All requests go through a trusted HTTPS API.

The API authenticates the session, resolves the current user from the identity provider, starts a database transaction, and supplies the verified user ID to the database context for that transaction. The database checks membership, school scope, assignment, and guardian relationships again.

A client must not be allowed to choose its own trusted database identity. If the chosen hosting product allows direct client database access, its native authenticated identity and row-level-security mechanism must replace this trusted-API context design. Never expose a service credential to the app.

## 2. Core relational model

All IDs are UUIDs. All school-owned records include `school_id`. Foreign keys should include school scope where practical, so a record from one school cannot be attached to another school's class or student.

| Table | Key fields | Purpose |
|---|---|---|
| `schools` | id, name, status, locale, created_at | Tenant/school record. |
| `user_accounts` | id, identity_subject, display_name, account_active | App account linked to provider identity. No password column. |
| `school_memberships` | id, school_id, user_id, role, status | Account's school-specific role. |
| `academic_years` | id, school_id, name, start_date, end_date, status | Academic year history. |
| `terms` | id, school_id, academic_year_id, name, dates | Terms within an academic year. |
| `school_classes` | id, school_id, academic_year_id, name, stream_name, active | Classes/streams. |
| `subjects` | id, school_id, name, code, active | School subjects. |
| `students` | id, school_id, admission_number, display_name, class_id, status | Student identity and current placement. |
| `staff_profiles` | id, school_id, user_id, staff_number, status | Staff employment profile. |
| `teaching_assignments` | id, school_id, staff_user_id, class_id, subject_id, academic_year_id, status | Teacher's permitted class/subject scope. |
| `guardian_student_links` | id, school_id, guardian_user_id, student_id, verification_status, verified_by, verified_at | Verified parent/guardian relationship. |
| `audit_events` | id, school_id, actor_user_id, action, entity_type, entity_id, server_created_at | Append-only sensitive-action history. |

Later modules add attendance, assessments, marks, fee structures, invoices, payment entries, receipts, homework, announcements, messages, attachments and sync-operation receipts. Do not combine unrelated financial and academic records in a single generic table.

## 3. Integrity constraints

- Unique school admission number: `UNIQUE (school_id, admission_number)`.
- Unique active membership: at most one row per `(school_id, user_id)`; change status rather than creating duplicate membership rows.
- Class, subject, year and student foreign keys must be scoped to the same school.
- A teaching assignment must reference a teacher membership in that school and a class/subject/year from that school.
- A guardian link must reference a guardian membership and student in the same school.
- Only authorized school staff may verify a guardian link. Store verifier and timestamp.
- Attendance uniqueness: one record per `(school_id, student_id, attendance_session_id)`.
- Sync operations have globally unique `operation_id`; store final result so retries are idempotent.
- Financial entries are append-only after posting. Reversals/corrections create linked records and audit events.
- Academic results retain their academic year and term when a student is promoted.

## 4. Role and record access matrix

| Data/action | School admin | Assigned teacher | Verified guardian |
|---|---|---|---|
| School setup | Manage own school | No | No |
| Student profiles | Manage own school | Minimum assigned roster fields | Linked children, minimum fields |
| Attendance | School-wide | Assigned classes | Linked children, read-only |
| Marks/results | School-wide | Assigned subjects/classes; publish only if separately granted | Linked children, read-only after publication |
| Fees | Manage school records | No by default | Linked children, read-only |
| Guardian verification | Authorized staff only | No | Cannot verify own link |
| Staff and assignments | Manage own school | Read own assignments | No |
| Audit history | Authorized school scope | No general access | No |

Platform-owner status is not a blanket permission to browse student records. Exceptional support access must be explicitly approved, time-limited and audited.

## 5. PostgreSQL row-level-security pattern

Enable row-level security on every tenant-owned table. Policies must be fail-closed. The following is a pattern, not a complete deployable migration:

```sql
ALTER TABLE public.school_memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.students ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.school_classes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teaching_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.guardian_student_links ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.school_memberships FORCE ROW LEVEL SECURITY;
ALTER TABLE public.students FORCE ROW LEVEL SECURITY;
ALTER TABLE public.school_classes FORCE ROW LEVEL SECURITY;
ALTER TABLE public.teaching_assignments FORCE ROW LEVEL SECURITY;
ALTER TABLE public.guardian_student_links FORCE ROW LEVEL SECURITY;
```

A trusted API may set a transaction-local identity context only after validating the external session. A conceptual helper is:

```sql
-- The API, not the mobile app, sets this inside each transaction.
SELECT set_config('app.authenticated_user_id', :verified_user_uuid, true);
```

Policies then call narrowly scoped database functions to check:
1. the account is active;
2. the user has an active membership for the row's school;
3. the membership role permits the action;
4. a teacher is assigned to the class/subject, or a guardian link is verified;
5. the target record belongs to the same school.

**Critical deployment rule:** this pattern is safe only when untrusted clients cannot connect to the database or set the trusted identity context themselves. Use a restricted API database role, parameterized SQL, transaction-local context, fixed `search_path` for any `SECURITY DEFINER` functions, and no service credentials in the APK. If these conditions cannot be enforced, do not deploy this pattern; use the chosen provider's documented identity-aware RLS integration instead.

## 6. Required database security tests

Run these tests against a disposable database before any real data is loaded:

1. School A admin cannot select, insert, update or delete School B rows.
2. Teacher cannot access a class or subject without a current assignment.
3. Guardian cannot access a student until the school verifies the link.
4. Guardian cannot alter their own verification status or verifier fields.
5. Suspended/revoked memberships lose access immediately on the next request.
6. Changing a client-supplied `school_id`, `user_id`, `role` or student ID does not grant access.
7. Cross-school foreign-key combinations are rejected.
8. Duplicate attendance/session and duplicate sync operation IDs are rejected or return the original idempotent result.
9. Posted fee records cannot be silently overwritten or deleted.
10. Audit events cannot be edited/deleted by ordinary application roles.
11. Database errors do not disclose student data, SQL internals, tokens or credentials.
12. A database connection without verified request context sees no tenant data.

## 7. Deployment and cost guardrails

- This blueprint does not select a hosting provider or create an account.
- No database is deployed and no paid service is activated by adding this document.
- A production system requires an available host, network access, monitoring, backups and restore testing. Free quotas can change or pause; no unlimited free uptime is promised.
- If the school cannot approve ongoing hosting and maintenance, keep the app in a synthetic-data development stage and do not promise live parent/teacher synchronization.

## 8. Implemented PostgreSQL baseline (development only)

The repository now contains:
- `backend/db/migrations/0001_core_school_schema.sql`: initial tenant and academic structure.
- `backend/db/migrations/0002_row_level_security.sql`: RLS policies for the trusted API database role.
- `backend/db/tests/0001_core_schema_smoke.sql`: synthetic foreign-key, uniqueness and guardian-verification checks.
- `backend/db/tests/0002_row_level_security.sql`: synthetic cross-school isolation and verified-guardian visibility checks.

The RLS migration creates a non-login `school_app_api` role. The production API connection role must explicitly `SET LOCAL ROLE school_app_api` within each transaction, set `app.user_id` from the authenticated session (never from a request field), and must not own the tables or have superuser/`BYPASSRLS` privileges. The mobile app must have no database connection or database secret.

The application role has no DELETE permission on school records. Use status changes, archival and audited corrections instead of deleting school history. The baseline currently gives school administrators insert/update access, assigned teachers read access to assigned-class students, and guardians read access only to verified linked children. Some modules and finer field-level rules still need to be added as those modules are implemented.

**Important limitations:** custom PostgreSQL settings are not a way to authenticate untrusted database clients. This design is safe only behind a trusted API that validates identity before setting the context. A compromised API credential or an API endpoint that lets clients choose the user ID would defeat the boundary. The schema and RLS tests are not a substitute for an independent security review, production API tests, backup/restore testing or school approval. No live database or hosting service is deployed.


## 9. Trusted API implementation (development, not deployed)

The repository now includes a Node.js 22 / TypeScript API service in `backend/src/`:
- JWT validation using a configured JWKS endpoint, exact issuer and audience.
- Identity-subject resolution only after token validation.
- Transaction-scoped `SET LOCAL ROLE school_app_api` and `app.user_id`.
- Authenticated account context, school class list and paginated student read endpoints.
- Generic error responses with request IDs and no-store response headers.
- Health and database-readiness endpoints.
- Automated API route tests and strict TypeScript checking in GitHub Actions.

Attendance write/sync is now implemented; other school modules still need their API endpoints. No identity provider or production database/host has been selected. Account subjects must be provisioned from a school-approved identity provider before sign-in can work. The production database login must be granted membership in `school_app_api`, must not own protected tables, and must not have superuser or `BYPASSRLS` privileges. The API has not been independently security-reviewed or deployed.


## 10. Attendance storage and offline sync

A fourth migration, `backend/db/migrations/0004_attendance_records.sql`, creates dated student-class enrollment history and daily attendance records. Separate school-scoped foreign keys preserve historical class references after a student is promoted; the API checks that the student was enrolled in the submitted class on the attendance date. Row-level policies allow school administrators to record attendance and teachers only for assigned classes; parents can read attendance only for verified linked children. The application role cannot update or delete attendance history.

The trusted API now implements `POST /v1/schools/{schoolId}/attendance/sync`. It validates batches (maximum 200), rejects client-supplied actor IDs, derives the actor and role from the verified session and database membership, and uses transaction-scoped advisory locks plus operation receipts to make retries idempotent. Invalid or unauthorized operations receive per-operation rejection codes. Real-device offline queue integration and a deployed identity provider/server remain outstanding.
