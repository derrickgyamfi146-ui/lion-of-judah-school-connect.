# One-time first school administrator setup

Status: the trusted operator CLI and automated tests are implemented. It has **not** been run against a production database because no production database is deployed.

## Sign-in role selection

The Android sign-in screen lets a person choose Administrator, Teacher, Parent / Guardian, or Student before entering their school credentials. This is a navigation and membership-selection aid only: after authentication, the app matches the choice against an active membership returned by the trusted school API. A mismatch signs the session back out. The selected label never creates or grants a role.

The initial administrator is created by the trusted operator CLI in a pending state. The CLI generates an eight-digit numeric, one-time activation PIN using a cryptographic random number generator. The database stores only a keyed HMAC-SHA-256 digest; the API and trusted CLI share a separate 32-byte-or-longer activation pepper kept in protected secret storage. The Android app asks for that PIN on the administrator's first sign-in; the authenticated API verifies the Supabase Auth identity, checks the PIN and activates the matching pending membership. The PIN expires after 48 hours, is accepted once, is rate-limited, and its redemption is audited. The app never grants administrator permissions based on the selected role or a local PIN comparison.

## Why this is a CLI, not an app screen

The first administrator must be created before any school user can be authorized. A public HTTP bootstrap endpoint would let an unauthenticated caller try to claim the school's administrator role. The mobile app therefore cannot create the first school, account, membership or role.

The initial school and pending first-administrator membership are created by an authorized operator in a trusted environment using the database schema-owner connection. The normal mobile/API database role `school_app_api` is explicitly rejected by the CLI. The app's activation endpoint does not create schools, identities or arbitrary roles; it can only redeem a code already issued for the matching pending administrator.

## Before running it

1. The school must approve the named person as the first administrator and confirm the person controls the email address to be used.
2. In Supabase Dashboard → Authentication → Users, create or invite that person's email/password account. Keep email confirmation enabled; do not enable unrestricted public school-role assignment. Keep the project on Spark; do not enable public sign-up or phone/SMS authentication. Do not share the person's password with the developer or put it in a script.
3. Copy the exact Supabase Authentication **UID** for that account from the Supabase Dashboard. The Supabase Auth user UUID, not the email address, is the value mapped to `user_accounts.identity_subject`.
4. A trusted operator must deploy the full PostgreSQL migration chain through `0018_initial_admin_activation_codes.sql` and API environment first. The initial-admin CLI cannot run until the tables and `school_app_api` role exist.
5. Obtain a temporary, protected database connection for the schema-owner/operator role that owns `schools`, `user_accounts`, `school_memberships`, `audit_events` and `admin_activation_codes`. Never use the mobile/runtime API database credentials. Prefer a separate short-lived operator credential and revoke/rotate it after provisioning.
6. Generate an activation pepper in a trusted terminal with `openssl rand -hex 32`. Store the exact same value as the API secret `ADMIN_ACTIVATION_PEPPER` and as `BOOTSTRAP_ADMIN_ACTIVATION_PEPPER` for the one-time bootstrap command. For Cloudflare Workers, use `wrangler secret put ADMIN_ACTIVATION_PEPPER`. Never commit this value or paste it into chat.

## Run once

From the `backend/` directory after installing its dependencies, provide these environment variables through the trusted host's secret manager or secure terminal session:

- `BOOTSTRAP_DATABASE_URL`: protected operator/schema-owner PostgreSQL connection string.
- `BOOTSTRAP_SCHOOL_NAME`: the approved school name.
- `BOOTSTRAP_ADMIN_DISPLAY_NAME`: the approved administrator's display name.
- `BOOTSTRAP_SUPABASE_USER_ID`: exact user UUID from Supabase Authentication.
- `BOOTSTRAP_OPERATOR_REFERENCE`: name or accountable work reference for the authorized person running the setup; this is written to the audit event.
- `BOOTSTRAP_CONFIRMATION=CREATE_INITIAL_LION_OF_JUDAH_SCHOOL_ADMIN`: explicit confirmation.
- `BOOTSTRAP_ADMIN_ACTIVATION_PEPPER`: the same protected 32-byte-or-longer value configured as `ADMIN_ACTIVATION_PEPPER` in the API runtime.
- `BOOTSTRAP_DB_SSL=false`: optional, only for a disposable local test database. Production must use TLS verification.

The CLI generates an eight-digit numeric PIN automatically. After the transaction commits, it prints the PIN once. Deliver it directly to the approved administrator through a private channel. Do not save it in GitHub, screenshots, a shared group, or this chat. The PIN expires after 48 hours.

Then run:

```sh
npm install --no-audit --no-fund
npm run bootstrap:initial-admin
```

Do not place database URLs, passwords, Supabase secret keys or ID tokens in GitHub source, the APK, screenshots, logs or chat messages.

## Safeguards implemented

- There is no public bootstrap endpoint and no self-selected role in the app.
- The CLI refuses the runtime `school_app_api` role and requires the trusted database owner for all five protected bootstrap/activation tables.
- It takes a PostgreSQL transaction-scoped advisory lock to prevent concurrent bootstrap attempts.
- It refuses to proceed unless the school, account and membership tables are all empty. It does not update or promote existing accounts.
- It inserts the school, Supabase Auth user UUID mapping, `pending` `school_admin` membership, activation-code hash and audit event in one transaction. The audit captures the operator reference and database role; it does not invent an app-user actor before one exists. Any failure rolls back all inserts.
- It uses parameterized SQL, bounded input validation and a ten-second lock timeout.
- The CLI prints generated record IDs and the one-time eight-digit activation PIN once after a successful commit; it never prints passwords or tokens. The database stores only the keyed HMAC digest, not the PIN.
- Automated tests cover invalid inputs, runtime-role refusal, owner-role checks, rollback, empty-database enforcement, successful provisioning, audit creation and rejection of a second run.

## After provisioning

- Configure the deployed app with the real HTTPS `SCHOOL_API_BASE_URL`; the Supabase adapter is reached only when this valid URL is present.
- The approved administrator signs in with the same Supabase Auth account whose UUID was provisioned and enters the one-time code on the administrator sign-in screen.
- The API activates the pending membership only when the bearer token resolves to that exact Supabase Auth user UUID and the code is valid, unexpired and unused. It records `initial_school_admin_activation_redeemed` in the audit log.
- After this first activation, the administrator signs in normally and does not need the code again.
- The API resolves the signed Supabase access token's UID to the database account and then checks the active school membership. Supabase Auth login alone does not grant access. The code redemption endpoint is rate-limited to five attempts per authenticated identity per 15-minute window.
- Test the administrator session and permissions against the deployed API before adding staff, guardians or real learner data.
- Retire or rotate the temporary schema-owner credential and retain a protected record of the bootstrap audit event.


## Reissue an expired first-administrator code

Only use this after the original code expires or is lost and the first administrator's membership is still pending. The trusted operator command invalidates every earlier unused code for that same pending membership, generates a replacement and audits the operator reference. It refuses an active/non-pending membership and does not create or promote another administrator.

From `backend/`, provide these values through the protected secret manager or secure terminal:

- `ADMIN_ACTIVATION_DATABASE_URL`: temporary TLS-protected schema-owner connection.
- `ADMIN_ACTIVATION_SCHOOL_ID`: school UUID printed by the initial bootstrap.
- `ADMIN_ACTIVATION_SUPABASE_USER_ID`: exact UID of the approved administrator.
- `ADMIN_ACTIVATION_OPERATOR_REFERENCE`: accountable operator/work reference.
- `ADMIN_ACTIVATION_PEPPER`: the same protected pepper used by the deployed API.
- `ADMIN_ACTIVATION_CONFIRMATION=ISSUE_NEW_LION_OF_JUDAH_ADMIN_ACTIVATION`.
- `ADMIN_ACTIVATION_DB_SSL=false`: only for a disposable local test database; never production.

Run:

```sh
npm run issue:initial-admin-activation
```

The replacement eight-digit PIN is printed once and is valid for 48 hours. Deliver it directly to the same approved administrator. Never put it in source control, a shared group, logs, or chat.

## Important limits

This is a **one-time first-admin bootstrap and activation flow**, not a complete account invitation and lifecycle system. The safe workflow for creating additional staff and guardian Supabase Auth accounts, mapping their UIDs, changing roles and disabling/revoking sessions still needs to be completed and tested. No production bootstrap has occurred yet.


## Additional teacher, guardian and staff accounts

Once the initial administrator is active and the production API/database include migration `0019_school_member_invitations.sql`, routine onboarding should be done by the school administrator from **School accounts → Invite** in the Android app. The admin enters the school-approved name and role (and staff number for teachers/staff), then sends the generated one-time code privately to that person. The code is valid for seven days and only its SHA-256 hash is stored. The recipient creates or signs in to a Supabase Auth email/password account, verifies the email address, and redeems the code in the app. The server creates the membership for the role in the invitation; the person cannot choose or elevate their role. This in-app flow does not create or verify guardian-child links and does not assign teachers to classes.

After the first administrator is established, a trusted operator can still map additional pre-created Supabase Auth identities using `npm run provision:school-member` from the backend directory for controlled recovery/exceptional provisioning. Do not use this CLI as the normal parent/teacher workflow.

The command accepts only `teacher`, `guardian`, and `staff`. It refuses school-admin and student roles. It requires the school ID, exact Supabase Auth user UUID, approved display name, an approval reference supplied from the school's written/recorded authorization, an operator reference, explicit confirmation, and a protected schema-owner database connection. A staff number is required for teachers and staff.

The operator must inspect and verify the school's approval independently before running the command. The command records the approval reference for audit; it does not authenticate a signed document or independently prove the operator's identity. It creates no Supabase Auth password/account and sends no invitation. The Supabase Auth identity must already exist.

A teacher membership does not create class/subject assignments. A guardian membership does not create or verify any child link. The school must complete those sensitive actions separately. Existing conflicting, suspended, revoked or disabled identities are not changed automatically.

CI includes PostgreSQL integration coverage for the first administrator, teacher and guardian creation, staff profile creation, idempotent retry, role refusal, and absence of an automatic guardian-child link. This does not mean the command has been run against production.
