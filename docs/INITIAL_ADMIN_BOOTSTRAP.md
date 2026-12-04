# One-time first school administrator setup

Status: the trusted operator CLI and automated tests are implemented. It has **not** been run against a production database because no production database is deployed.

## Why this is a CLI, not an app screen

## Sign-in role selection

The Android sign-in screen lets a person choose Administrator, Teacher, Parent / Guardian, or Student before entering their school credentials. This is a navigation and membership-selection aid only: after authentication, the app matches the choice against an active membership returned by the trusted school API. A mismatch signs the session back out. The selected label never creates or grants a role.

The initial administrator remains provisioned through the trusted operator CLI described below. A public administrator activation-code field is not enabled yet because this repository does not currently have a server-side, single-use code issuance and redemption flow. Do not add a local code comparison or hard-coded code: either would be bypassable and would falsely imply administrator security. A future code flow must be generated, stored as a protected hash, time-limited, single-use, rate-limited, audited, and redeemed by the server before it creates the initial membership.


The first administrator must be created before any school user can be authorized. A public HTTP bootstrap endpoint would let an unauthenticated caller try to claim the school's administrator role. The mobile app therefore cannot create the first school, account, membership or role.

The setup is performed once by an authorized operator in a trusted environment using the database schema-owner connection. The normal mobile/API database role `school_app_api` is explicitly rejected by the CLI.

## Before running it

1. The school must approve the named person as the first administrator and confirm the person controls the email address to be used.
2. In Firebase Console, create that person's email/password account manually under Authentication. Keep the project on Spark; do not enable public sign-up or phone/SMS authentication. Do not share the person's password with the developer or put it in a script.
3. Copy the exact Firebase Authentication **UID** for that account from the Firebase Console. The UID, not the email address, is the value mapped to `user_accounts.identity_subject`.
4. A trusted operator must deploy the full PostgreSQL migration chain and API environment first. The initial-admin CLI cannot run until the tables and `school_app_api` role exist.
5. Obtain a temporary, protected database connection for the schema-owner/operator role that owns `schools`, `user_accounts`, `school_memberships` and `audit_events`. Never use the mobile/runtime API database credentials. Prefer a separate short-lived operator credential and revoke/rotate it after provisioning.

## Run once

From the `backend/` directory after installing its dependencies, provide these environment variables through the trusted host's secret manager or secure terminal session:

- `BOOTSTRAP_DATABASE_URL`: protected operator/schema-owner PostgreSQL connection string.
- `BOOTSTRAP_SCHOOL_NAME`: the approved school name.
- `BOOTSTRAP_ADMIN_DISPLAY_NAME`: the approved administrator's display name.
- `BOOTSTRAP_FIREBASE_UID`: exact UID from Firebase Authentication.
- `BOOTSTRAP_OPERATOR_REFERENCE`: name or accountable work reference for the authorized person running the setup; this is written to the audit event.
- `BOOTSTRAP_CONFIRMATION=CREATE_INITIAL_LION_OF_JUDAH_SCHOOL_ADMIN`: explicit confirmation.
- `BOOTSTRAP_DB_SSL=false`: optional, only for a disposable local test database. Production must use TLS verification.

Then run:

```sh
npm install --no-audit --no-fund
npm run bootstrap:initial-admin
```

Do not place database URLs, passwords, Firebase service-account files or ID tokens in GitHub source, the APK, screenshots, logs or chat messages.

## Safeguards implemented

- There is no public bootstrap endpoint and no self-selected role in the app.
- The CLI refuses the runtime `school_app_api` role and requires the trusted database owner for all four protected tables.
- It takes a PostgreSQL transaction-scoped advisory lock to prevent concurrent bootstrap attempts.
- It refuses to proceed unless the school, account and membership tables are all empty. It does not update or promote existing accounts.
- It inserts the school, Firebase UID mapping, active `school_admin` membership and audit event in one transaction. The audit captures the operator reference and database role; it does not invent an app-user actor before one exists. Any failure rolls back all inserts.
- It uses parameterized SQL, bounded input validation and a ten-second lock timeout.
- The CLI prints generated record IDs only; it never prints passwords or tokens.
- Automated tests cover invalid inputs, runtime-role refusal, owner-role checks, rollback, empty-database enforcement, successful provisioning, audit creation and rejection of a second run.

## After provisioning

- Configure the deployed app with the real HTTPS `SCHOOL_API_BASE_URL`; the Firebase adapter is reached only when this valid URL is present.
- The approved administrator signs in with the same Firebase account whose UID was provisioned.
- The API resolves the signed Firebase token's UID to the database account and then checks the active school membership. Firebase login alone does not grant access.
- Test the administrator session and permissions against the deployed API before adding staff, guardians or real learner data.
- Retire or rotate the temporary schema-owner credential and retain a protected record of the bootstrap audit event.

## Important limits

This is a **one-time first-admin bootstrap**, not a complete account invitation and lifecycle system. The safe workflow for creating additional staff and guardian Firebase accounts, mapping their UIDs, changing roles and disabling/revoking sessions still needs to be completed and tested. No production bootstrap has occurred yet.


## Additional teacher, guardian and staff accounts

After the first administrator is established, a trusted operator can map additional pre-created Firebase identities using `npm run provision:school-member` from the backend directory.

The command accepts only `teacher`, `guardian`, and `staff`. It refuses school-admin and student roles. It requires the school ID, exact Firebase UID, approved display name, an approval reference supplied from the school's written/recorded authorization, an operator reference, explicit confirmation, and a protected schema-owner database connection. A staff number is required for teachers and staff.

The operator must inspect and verify the school's approval independently before running the command. The command records the approval reference for audit; it does not authenticate a signed document or independently prove the operator's identity. It creates no Firebase password/account and sends no invitation. The Firebase identity must already exist.

A teacher membership does not create class/subject assignments. A guardian membership does not create or verify any child link. The school must complete those sensitive actions separately. Existing conflicting, suspended, revoked or disabled identities are not changed automatically.

CI includes PostgreSQL integration coverage for the first administrator, teacher and guardian creation, staff profile creation, idempotent retry, role refusal, and absence of an automatic guardian-child link. This does not mean the command has been run against production.
