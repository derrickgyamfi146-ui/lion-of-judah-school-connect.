# Authentication and Access-Control Implementation Plan

Status: design specification for Milestone 1. This is not yet a deployed authentication system or a security audit.

## 1. Security principles

1. Authentication proves who is signed in; authorization decides what that person may do.
2. Every request to shared data is authorized by the server/database. Hiding a button in Flutter is not security.
3. Every school-owned record is scoped to a school. A user's active school membership must be checked for every operation.
4. The client never chooses its own trusted role, school membership, guardian link, or teacher assignment.
5. A local/offline action is provisional until the server accepts it. On sync, the server repeats all authorization and validation checks.
6. Collect and cache only the minimum student information needed for the signed-in role.
7. Sensitive actions are recorded in an append-only audit trail.

## 2. Account and membership model

Keep identity separate from school membership:

- `users`: stable account identity and account status.
- `schools`: tenant/school record.
- `school_memberships`: user_id, school_id, role, status, created_at, approved_by.
- `guardian_student_links`: school_id, guardian_user_id, student_id, verification_status, verified_by, verified_at, permitted_actions.
- `teaching_assignments`: school_id, staff_user_id, class_id, subject_id, academic_year_id, status.

A user may have more than one school membership in the future. The active school context is selected from memberships already granted by the server; it is never accepted merely because the app sends a school_id.

Initial roles:
- platform_owner
- school_admin
- teacher
- parent_guardian
- student (optional and disabled until the school requests it)

Do not create a universal shared admin password or a shared PIN that grants access to student records.

## 3. Sign-in lifecycle

1. User signs in through the selected authentication provider over a secure connection.
2. Server returns a session/token with an expiry and revocation mechanism.
3. App requests the user's active memberships and permitted capabilities.
4. Server verifies membership status before returning school data.
5. App stores session material using Android secure storage; never put passwords or long-lived secrets in ordinary SQLite tables, logs, source code, or GitHub.
6. On logout, revoke the session where supported and clear the user's private cached data from the device.
7. School administrators can disable an account or membership. A revoked account must be rejected at the next server request/sync.
8. If a device is lost, an administrator can revoke its sessions. Offline access cannot be remotely revoked until that device reconnects; therefore local cache must be minimized and protected by the device lock.

Authentication decision updated: Firebase Authentication is no longer the target provider. The selected direction is a school-controlled authentication service in the existing backend, using PostgreSQL accounts/memberships, securely hashed passwords, short-lived access tokens and rotating/revocable refresh sessions. This replacement is not implemented or deployed yet. Follow `SELF_HOSTED_AUTH_MIGRATION.md` for the required implementation and security gates. Do not configure a new Firebase project for this app.

## 4. Authorization checks

For every server read or write, enforce all applicable checks:

- Is the session valid, unexpired, and not revoked?
- Is the account active?
- Does the account have an active membership in the requested school?
- Is the requested record actually owned by that school?
- Does the role permit this action?
- If teacher: is the teacher assigned to this class/subject/year?
- If parent/guardian: is the student link verified and does it permit this specific data/action?
- If student: is the record for that student's own account and within the student feature policy?
- Is the operation valid for the current academic year/term and record state?

Reject by default if any check is missing or cannot be established. Never trust school_id, role, student_id, class_id, or actor_user_id supplied by the mobile client without looking them up against authenticated server-side records.

## 5. Permission baseline

| Capability | Platform owner | School admin | Assigned teacher | Verified guardian | Student |
|---|---|---|---|---|---|
| Platform configuration | Yes | No | No | No | No |
| School settings | Support-only, audited | Yes | No | No | No |
| Manage school accounts | No routine access | Yes | No | No | No |
| Student profile | No routine access | Yes | Limited assigned students | Linked children, limited fields | Own limited profile |
| Attendance | No routine access | School-wide | Assigned classes | Own linked children, read-only | Own record, read-only |
| Marks/results | No routine access | School-wide | Assigned subjects/classes | Own linked children, read-only | Own results, read-only |
| Fees and receipts | No routine access | Yes | No by default | Own linked children, read-only | No by default |
| Homework | No routine access | School-wide | Assigned classes/subjects | Linked children, read-only | Own assigned work |
| Guardian relationship verification | No routine access | Yes, authorized staff | No | Cannot self-verify | No |

“Platform owner” is a technical platform role, not permission to casually browse children's records. Any exceptional support access must be time-limited, justified, approved, and audited. Prefer support tools that expose system health and metadata without student content.

## 6. Sensitive workflow rules

### Guardian linking
- A guardian cannot gain access by entering a student's name or admission number alone.
- School staff verify the relationship using the school's existing records and an approved contact/identity check.
- Record who verified it, when, and what access was granted.
- Support multiple guardians per student and multiple children per guardian.
- Provide a way to suspend or correct a mistaken link, with an audit event.

### Teacher access
- Teachers see only classes, subjects, and academic years assigned to them.
- Assignment changes take effect on the server; old cached data is cleared or marked unavailable when the app reconnects.
- A teacher cannot grant themselves assignments.

### Fees and results
- Posted payments and published results are not silently overwritten.
- Corrections require a reason and create an audit event with before/after values and actor.
- Draft marks can be edited by authorized staff; publishing is a separate permissioned action.
- Financial records use unique references and preserve a correction trail.

## 7. Audit events

Record at minimum: school_id, actor_user_id, action, entity_type, entity_id, server_timestamp, outcome, and a minimal change summary. Audit:
- account and membership creation, suspension, role changes;
- guardian link verification, suspension, and correction;
- student profile changes;
- attendance edits after submission;
- marks entry, changes, and publication;
- fee entry, reversal, receipt issue, and correction;
- exports and bulk imports;
- sensitive data access where practical.

Do not log passwords, authentication tokens, full payment credentials, or unnecessary student personal data.

## 8. Offline access boundaries

Offline mode may allow a signed-in user to:
- view only the last authorized data cached for that user;
- capture attendance for classes previously downloaded to that device;
- prepare marks drafts only for previously assigned classes/subjects;
- draft homework or messages.

Offline mode must not allow:
- creating or promoting users or changing roles;
- verifying guardian-child links;
- changing school ownership or security settings;
- finalizing payments, publishing results, or making other irreversible shared changes;
- downloading arbitrary records by changing an ID.

Every queued operation carries a unique operation_id and is re-authorized on the server during sync. If the account or assignment has been revoked, reject the operation and explain why. High-risk conflicts go to an authorized review queue; do not use last-write-wins for fees, marks, identity, or guardian links.

## 9. Security acceptance tests

Do not call the security milestone complete until these tests pass against the real server/API:

1. A parent cannot read another parent's child by guessing/changing a student ID.
2. A teacher cannot read or edit a class outside their current assignment.
3. A teacher cannot publish results unless explicitly granted that permission.
4. A school admin from School A cannot read or modify School B records, even when sending School B's school_id and record IDs.
5. A disabled user and a revoked session are rejected.
6. A guardian cannot self-approve an unverified child link.
7. A modified mobile request cannot grant itself a role or membership.
8. Duplicate sync operation IDs do not create duplicate attendance or fee entries.
9. A queued offline action is rejected if the user's membership/assignment was revoked before sync.
10. Fee and result corrections preserve an audit trail.
11. Logout clears private cached records and session secrets from the app's accessible storage.
12. App upgrade preserves local data and applies database migrations without wiping records.

## 10. Delivery sequence

- Define backend API and server-side permission contract.
- Select authentication and hosting only after cost and operating constraints are checked.
- Implement account/session lifecycle.
- Implement school membership and role resolution.
- Add server-side tenant isolation and record-level checks.
- Add guardian verification and teacher assignments.
- Connect the Flutter app to the permission-aware API.
- Add offline cache scoping, outbox sync authorization, and revocation handling.
- Run the acceptance tests above before any real student information is entered.

## 11. Release gate

Use fictional test data only during development. Do not upload real student names, photos, medical information, guardian contacts, marks, or fee balances until the school has approved the data handling, account administration, backups, and access rules. This document is a design plan, not a claim that those protections are already implemented.

## Current Flutter session implementation

The mobile foundation now includes an in-memory `AuthSessionController` that:
- delegates credential verification to the `AuthRepository` adapter contract;
- accepts a session only when the account is active and has an active school membership;
- permits switching only among active memberships already returned by the trusted authentication adapter;
- refreshes account/membership context through the adapter;
- invalidates the in-memory session if refresh fails, rather than continuing to rely on stale role data;
- clears in-memory session state even if remote sign-out reports an error.

This controller does not implement a network provider, token storage, secure Android storage, server-side authorization, or cache deletion. Those remain release blockers. Credentials and tokens must stay inside a future concrete provider and Android secure storage, never ordinary SQLite or logs. Server-side permission checks remain mandatory for every request and queued sync operation.


## Current trusted API client implementation

The mobile repository now also includes `SchoolApiClient`:
- Calls `GET /v1/me` using a caller-supplied bearer token and parses the server's account/membership response into the app's domain model.
- Recognizes the backend's `guardian` role as the app's parent/guardian role.
- Fetches authorized class lists and paginated student pages over HTTPS.
- Rejects non-HTTPS API base URLs, empty tokens and malformed account/roster responses.
- Does not persist or log access tokens.

The API response shape and OpenAPI `AccountContext` schema now match the mobile account model. General `staff` accounts receive dashboard-only navigation hints by default; the server remains the real authorization boundary.

This is an API client, not a complete sign-in solution. A school-approved identity provider, secure Android token storage, a concrete `AuthRepository`, app navigation wiring and real server deployment are still required.


## Current sign-in screen

A reusable Flutter `SignInScreen` now provides:
- email/username and password fields with required-field validation;
- password visibility toggle and disabled controls while signing in;
- safe, user-displayable authentication errors;
- delegation to the injected `AuthSessionController`, with no local hard-coded credentials or locally assigned roles;
- a success callback for the app shell to navigate after the authentication adapter accepts the account.

The screen is deliberately not wired to a fake provider. The project still needs the school-approved identity provider, concrete `AuthRepository`, secure Android token storage, and deployed HTTPS API before users can sign in for real. The form itself does not authenticate anyone.

## Authenticated app navigation shell

The Flutter app now has a reusable `AuthenticatedSchoolApp` shell. When the host supplies an `AuthSessionController`, school cache and optional attendance/roster-sync dependencies, it:
- starts on the sign-in screen;
- opens the authenticated school workspace only after the injected authentication adapter accepts the account;
- provides a sign-out action that clears the in-memory session and returns to sign-in even if remote sign-out reports an error;
- passes the optional authenticated roster refresher to the workspace, where refresh is always guarded by the active session.

The shell deliberately does not construct a demo account, hard-code credentials, choose an identity provider, or invent an API endpoint. `main.dart` remains a clearly labelled foundation preview until a real provider and approved service configuration exist. The shell is an integration component, not proof of production authentication.

## Secure Android session storage and startup restoration

The mobile foundation now includes `SecureSessionTokenStore`, backed by `flutter_secure_storage`:
- stores only server-issued access and optional refresh tokens;
- exposes a token-provider method for authenticated API requests;
- clears both tokens on sign-out;
- does not store passwords or tokens in ordinary SQLite;
- treats an incomplete/interrupted token replacement as signed out.

`AuthSessionController.restoreSession()` now supports app-startup restoration by asking the injected authentication repository to revalidate the saved session with the server. It never restores account roles from local cache alone. If the saved session cannot be refreshed, the controller clears its in-memory account and requires reauthentication.

These are reusable components, not a complete authentication provider. The app shell does not yet automatically invoke startup restoration, and no real login endpoint, token issuer, refresh-token rotation/revocation service, secure-cache deletion workflow, or deployed API host has been configured. Those remain release blockers. Android backup exclusions and real-device upgrade/restore tests are also required before production.


## Latest implementation status (2 December 2026)

The provider-neutral adapter now exists in `mobile/lib/auth/secure_auth_repository.dart`. It implements the `AuthRepository` contract by asking an injected `IdentityProviderSessionClient` for provider-issued tokens, persisting them with `SessionTokenStore`, and then retrieving the account and memberships from the school API. The API remains authoritative; provider tokens alone do not grant school access. Startup session restoration is wired through the authenticated app shell and revalidates with the server.

The adapter is covered by automated tests and the current CI run passes Flutter analysis/tests, Android debug build, backend API checks, and PostgreSQL schema/security tests. This is not a deployed sign-in system: no identity provider, production API endpoint, issuer/JWKS/audience configuration, or production credentials have been selected or deployed.

The existing sign-in form currently collects an identifier and password for an injected provider SDK. Do not implement the deprecated OAuth password grant. If the chosen provider requires browser-based Authorization Code with PKCE, change the UI and adapter to launch that supported native-app flow rather than collecting the provider password in this app. See [Identity Provider Integration and Release Gate](IDENTITY_PROVIDER_INTEGRATION.md).


## One-time first school administrator bootstrap (3 December 2026)

A trusted operator-only CLI is now implemented at `backend/src/bootstrap-initial-admin-cli.ts`, with transactional logic in `backend/src/initial-admin-bootstrap.ts`. It maps a school-approved Firebase UID to the first active `school_admin` membership; it is not exposed over HTTP. The command requires a schema-owner/operator connection, refuses the runtime `school_app_api` role, acquires a transaction advisory lock, refuses any database with an existing school/account/membership, and creates the school, account, membership and audit event atomically. PostgreSQL CI covers successful provisioning and rejection of a second attempt. The tool has not been run against production because no production database exists. See `INITIAL_ADMIN_BOOTSTRAP.md` for the operator procedure.
