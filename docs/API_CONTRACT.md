# Mobile API Contract (Provider-Neutral)

Status: implementation contract only. No API server or authentication provider is deployed yet.

This contract keeps the Flutter app independent of a particular hosting vendor. The server is the authority for identity, school membership, assignments, guardian links, and all shared records. A local SQLite row or client-supplied role is never proof of permission.

## 1. Transport and common rules

- Use HTTPS only. Never send passwords, tokens, student records, or fee details over plain HTTP.
- JSON request and response bodies use UTF-8.
- All timestamps are ISO 8601 UTC strings. The device may retain a separate local capture timestamp for offline records.
- Every school-owned request is scoped by the authenticated server-side membership. A `school_id` in a URL/body is a requested scope, not authorization.
- The server derives `actor_user_id`, role, and membership from the verified session. It ignores or rejects client attempts to set those values.
- IDs are opaque strings (UUIDs recommended). Clients must not assume sequential IDs.
- Errors use a stable code and safe message. Never return stack traces, SQL details, secrets, or other students' data.
- Mutating requests accept an `Idempotency-Key` header. Retrying the same operation must not create a duplicate.

Example error shape:

```json
{
  "error": {
    "code": "membership_revoked",
    "message": "Your school access has changed. Sign in again."
  },
  "request_id": "opaque-request-id"
}
```

## 2. Authentication and account context

The Android implementation uses Supabase Auth email/password for identity. The school API validates the signed Supabase access token (signature, issuer, audience, time claims and subject) and maps that subject to an internal account and active school membership. Firebase authentication alone does not grant any school role or permission.

The account lifecycle must provide these logical operations:

- Sign in with the Supabase Auth email/password identity and obtain a short-lived ID token.
- Fetch the current account and active school memberships from the trusted school API.
- Refresh the Supabase session and revalidate the school account/membership context.
- Keep ID tokens and other session material out of SQLite, logs, crash reports, and source control. Store client session material only in Android secure storage.
- Do not let a person choose their own server role. The four role labels on the sign-in screen are only a way to select the expected membership; the API must confirm that membership.
- The first school administrator is created through the trusted, one-time operator bootstrap after the school identifies and approves the administrator. There is no public first-admin or school-creation endpoint.
- After the first admin is active, school administrators can issue a single-use invitation for an approved teacher, parent/guardian or staff member. The code expires after seven days; only the SHA-256 hash is stored. The recipient creates or signs in to a Supabase Auth account, verifies the email in the Android flow, and redeems the code. The signed Supabase Auth subject is bound to the role already recorded in the invitation.
- Invitation acceptance creates membership only. A guardian must still be linked to each child by a separate school verification workflow; a teacher must still receive approved class/subject assignments. Invitation codes cannot grant administrator or student roles.

Logical account context:

```json
{
  "user": {
    "id": "user-id",
    "display_name": "Staff Member",
    "account_active": true
  },
  "memberships": [
    {
      "id": "membership-id",
      "school_id": "school-id",
      "school_name": "Lion of Judah International School",
      "role": "teacher",
      "status": "active"
    }
  ],
  "active_membership_id": "membership-id"
}
```

Allowed roles: `platform_owner`, `school_admin`, `teacher`, `parent_guardian`, and optional `student`. Allowed membership statuses: `active`, `pending`, `suspended`, and `revoked`. Unknown role/status values fail closed; clients must not guess a permission.

## 3. Required logical API resources

The exact URL prefix may be chosen by the server implementation, but the semantics below must remain stable.

| Resource | Operations | Server-side requirements |
|---|---|---|
| Account context and onboarding | Read / refresh; first-admin bootstrap; invite, list, revoke and redeem member invitations | The initial administrator is provisioned by a trusted operator; only school admins invite teachers/guardians/staff; a valid invite determines the role; never trust client-supplied role or user IDs. |
| Schools and academic setup | Read; admin create/update | School admin is restricted to their own school. Platform support access is exceptional and audited. |
| Classes and subjects | Read; admin manage | Enforce school ownership and academic-year status. |
| Students | Read; admin create/update/import | Teacher reads only assigned students; guardian reads only verified linked children and permitted fields. |
| Guardians | Read; admin verify/suspend links | A guardian cannot verify their own relationship. |
| Staff and assignments | Read; admin manage | Teachers cannot create or modify their own assignments. |
| Attendance | Read; create/correct | Teacher must be assigned to class; corrections require reason and audit event. |
| Assessments and results | Read; draft/update/publish | Teacher limited to assigned subjects/classes; publishing is a separate permission. |
| Fees and receipts | Read; admin record/reverse | Guardian sees only linked child's balances/receipts; preserve correction history. |
| Homework and materials | Read; assigned teacher create/update | Enforce class/subject assignment and school scope. |
| Announcements/messages | Read; authorized staff create | Audience is resolved by server, not arbitrary client student IDs. |
| Audit events | Restricted read / append | Clients cannot edit or delete audit history. |

## 3a. Request protection

- Guardian child-link request creation is limited to 10 submissions per authenticated account per 60-second window by default.
- A limited request returns HTTP 429, a `Retry-After` header, and error code `GUARDIAN_LINK_REQUEST_RATE_LIMITED`.
- The API also applies its general authenticated-account limit. Both in-process limits are defense in depth; a multi-instance production deployment must enforce shared limits at the gateway or reverse proxy.
- School member invitation creation, revocation and redemption are limited to 8 attempts per authenticated Supabase Auth subject per 15-minute window by default.
- A limited invitation request returns HTTP 429, a `Retry-After` header, and error code `MEMBER_INVITATION_RATE_LIMITED`.
- The raw invitation code is returned only by the creation response and must be delivered privately; list/history responses never return it. The server stores only its SHA-256 hash.

## 4. Snapshot download for offline use

A snapshot is returned only after the server checks the current session, active membership, role, teacher assignments, and guardian links.

The response includes:
- `school_id`, `membership_id`, `user_id`, and a server-issued snapshot/version marker;
- only the classes, students, subjects, and other fields this account is allowed to cache;
- a server timestamp and schema version;
- no secrets or data outside the user's current permissions.

The app replaces only the corresponding authorized cache scope in one local transaction. A snapshot for one school or account must never overwrite another account's cache. A failed or malformed response must not partially erase an existing cache.

## 5. Offline outbox and synchronization

Each queued operation has:
- globally unique `operation_id`;
- entity type and entity ID;
- operation type;
- payload and client schema version;
- device capture timestamp;
- current local sync state.

The server processes a batch as independent operations and returns one result per operation:

```json
{
  "results": [
    {
      "operation_id": "operation-uuid",
      "status": "accepted",
      "server_record_id": "record-id",
      "server_updated_at": "2026-12-02T12:00:00Z"
    },
    {
      "operation_id": "another-operation-uuid",
      "status": "rejected",
      "error_code": "assignment_revoked"
    }
  ]
}
```

Rules:
1. Repeating an already accepted `operation_id` returns its original outcome and does not duplicate the record.
2. The server rechecks session, account, membership, school ownership, assignment, guardian link, record state, and payload validity at sync time.
3. A revoked account or assignment cannot commit queued work.
4. Attendance duplicate rules are enforced on the server as well as locally.
5. Fees, published marks/results, identity links, and other sensitive records never use blind last-write-wins.
6. Rejections and conflicts remain visible to the user with a safe explanation; do not silently discard drafts.
7. The server response is authoritative for whether an operation was accepted.

## 6. Versioning and compatibility

- Prefix the deployed API with a version (for example, `/v1`).
- Additive response fields are allowed; clients ignore unknown optional fields.
- Removing or changing field meaning requires a new API version or a documented compatibility window.
- The server reports a minimum supported client version only when a security or data-integrity issue requires an upgrade.
- App releases use additive SQLite migrations; API changes must not require users to delete/reinstall the app.

## 7. Privacy, audit, and operational safeguards

- Use fictional records until the school approves real-data handling.
- Log request IDs and security outcomes, not passwords, tokens, or full student records.
- Audit role changes, guardian verification, student changes, attendance corrections, marks publication, fee changes, exports, and sensitive access.
- Provide an export/backup route controlled by the school. Test restoration, not just backup creation.
- Minimize offline student data and document that remote revocation cannot reach a disconnected device until it reconnects.
- No paid hosting, SMS, payment gateway, AI, or third-party data service is assumed by this contract. A real deployment still needs a continuously available server and connectivity; no unlimited free hosting is promised.

## 8. Release blockers

Do not enter real student data or call the product production-ready until:
- a real authentication provider and HTTPS API are deployed;
- database-level tenant and record permissions are tested;
- token storage uses Android secure storage;
- account switching and logout cannot expose another user's cached records;
- sync idempotency, revocation, conflict handling, backups, and restore are tested;
- the school approves who may create accounts, verify guardians, publish results, and record fees.


## Machine-readable contract

The OpenAPI 3.1 contract is in `backend/openapi.yaml`. Implemented authenticated reads currently include account context, academic years, terms (optionally filtered by academic year), active subjects for school administrators/teachers, classes, students, verified guardian-linked children, and the other documented school workflows. Academic years and terms are available to active school members; the subject catalogue is staff-only and teachers are further limited by database row-level security. School administrators can create academic years, terms within their selected academic year, classes within an academic year, and subjects. These write operations validate inputs and rely on school-membership checks plus database row-level security. Academic setup archive/reactivate is implemented in the main branch through `PATCH /v1/schools/{schoolId}/academic-records/{recordType}/{recordId}` for `academic-years`, `terms`, `classes`, and `subjects`. Only school administrators may use it; each change is audited in the same transaction. Archived items are hidden from ordinary lists and are available to administrators only through explicit `includeArchived=true` requests. Academic years cannot be archived while active terms/classes remain; classes cannot be archived while active students or active teacher assignments remain; subjects cannot be archived while active teacher assignments remain. New fee invoices are rejected for archived terms or academic years, and new results are rejected when the term, year, class, subject, or student-class relationship is inactive. Existing invoices, attendance, results, and historical references are retained; no records are deleted. Student admission is restricted to school administrators; when a class is selected, the API verifies that the class is active and belongs to an unarchived academic year. Each successful admission writes a school-scoped audit event in the same database transaction, so a failed audit also rolls back the student record. Offline drafts include a stable client-generated operation UUID; the API stores its accepted receipt in that same transaction and returns the original student on a matching retry. Reusing the ID with a different payload, school or actor is rejected, and the phone marks its encrypted draft accepted only after the API confirms success. The server URL is deliberately a placeholder; no production endpoint exists. The contract is validated for YAML syntax in GitHub Actions.
