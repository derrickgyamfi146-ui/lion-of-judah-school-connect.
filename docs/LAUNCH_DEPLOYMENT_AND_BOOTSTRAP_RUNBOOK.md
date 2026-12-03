# Launch deployment and first-admin runbook

**Status: prepared procedures; not deployed.** This document does not contain passwords, Firebase UIDs, private keys, or a production endpoint.

## Important no-billing decision

The mobile app and Firebase Authentication can stay on Firebase Spark, with no billing account or payment card. Spark does not host this Node.js API and PostgreSQL database. Firebase Hosting is for static web content, not this trusted database API.

No long-term, always-on, no-card host for both the API and PostgreSQL has been selected or verified for this school. Free-tier limits, sleep behavior, quotas, account availability, and terms can change. Do not describe a free trial or a provider requiring a billing account as a permanent free deployment.

Until a suitable host is approved, the app must remain in its clearly labelled setup/preview state. Do not set a made-up `SCHOOL_API_BASE_URL`, and do not put real school records into the app. Do not replace the trusted PostgreSQL API with direct mobile-to-database access.

## API container

The trusted API can be built from this directory:

```sh
docker build -t lion-of-judah-school-connect-api:release .
```

The container runs Node.js 22, listens on port 8080 by default, and provides:
- `GET /health` for process health;
- `GET /ready` for database readiness.

Place it behind HTTPS. The Android client must use the HTTPS API origin only. Do not expose PostgreSQL to the public internet and never embed database credentials in the APK.

## Separate database credentials

Use two database connection identities:

1. **Migration owner:** used only by a controlled operator to apply numbered SQL migrations and run bootstrap scripts. Keep this password out of the API container's normal runtime configuration.
2. **API login:** a non-owner login role that is a member of `school_app_api`. It must not be a table owner, superuser, or have `BYPASSRLS`. The API deliberately switches to `school_app_api` inside each user transaction.

The migration runner is:

```sh
cd backend
MIGRATION_DATABASE_URL='postgresql://DB_OWNER:...@DB_HOST:5432/SCHOOL_DATABASE' \
MIGRATION_DB_SSL=true npm run migrate
```

It takes a PostgreSQL advisory lock, applies each migration in its own transaction, records the filename in `public.schema_migrations`, and safely skips recorded migrations. It refuses to guess when an existing `public.schools` table has no migration ledger. Do not bypass that check; review and baseline any pre-existing database deliberately.

Back up an existing database before applying migrations. The CI runner uses a disposable PostgreSQL database only.

## Firebase identity and first administrator

Firebase Authentication proves the person's identity; the PostgreSQL school membership grants their school role. These are separate steps.

1. The school chooses the first administrator and confirms their contact details outside the app.
2. An authorized Firebase project operator creates that person's Email/Password account in the Firebase Console. Keep public self-registration disabled. Do not create a shared admin password.
3. The operator obtains the exact Firebase UID for that account from Firebase Console.
4. A trusted database operator runs `backend/db/bootstrap/first-school-admin.sql` after migration. Supply the school name, administrator display name, and verified Firebase UID with psql variables. The script creates the school, maps the UID, creates the first `school_admin` membership, and writes an audit event in one transaction.
5. The administrator signs in through the app. The server must resolve the Firebase UID to the created account and confirm the active school membership before returning school data.

Example command shape (replace every placeholder locally; never commit a populated command or terminal transcript):

```sh
psql "$MIGRATION_DATABASE_URL" \
  -v school_name="Lion of Judah International School" \
  -v admin_display_name="APPROVED ADMIN DISPLAY NAME" \
  -v firebase_uid="VERIFIED_FIREBASE_UID" \
  -f db/bootstrap/first-school-admin.sql
```

The first-admin script serializes its one-time check and refuses to run if an active school administrator already exists, the Firebase UID is already mapped, or a school with the same normalized name already exists. It does not create a Firebase login or set a password.

## Later staff and guardian accounts

Only after the first admin is active:
1. The school administrator approves the person's role and identity using the school's existing records.
2. An authorized Firebase operator creates that person's individual Email/Password account and provides the exact Firebase UID to the controlled operator.
3. A trusted operator runs `backend/db/bootstrap/provision-school-member.sql` with the school ID, approving administrator's Firebase UID, new Firebase UID, display name, role, and staff number where required.
4. The script checks the approving UID is an active school administrator for that school. It creates the account mapping and membership and writes an audit event transactionally.
5. For teachers, the administrator must still create explicit class/subject/year teaching assignments. A teacher membership alone does not grant a class roster.

Parents receive the `guardian` membership role. They still see no child records until the school verifies a guardian-child link through the normal school workflow. Creating a guardian account does not automatically link a child.

## Release environment variables

Configure these only in the API host's secret/configuration UI:

- `DATABASE_URL`: restricted API login connection string.
- `AUTH_JWKS_URL`: Firebase Secure Token public JWKS URL.
- `AUTH_ISSUER`: `https://securetoken.google.com/PROJECT_ID`.
- `AUTH_AUDIENCE`: exact Firebase project ID.
- `PORT`: host-provided port, usually 8080.
- `DB_SSL`: keep verified TLS enabled.

Set the Flutter build-time `SCHOOL_API_BASE_URL` to the deployed HTTPS API origin. Do not create a production APK until the API's `/ready` endpoint works and the account sign-in/authorization tests have been run against that real deployment.

## Backups and recovery

The no-billing Firebase Spark plan does not supply the managed PostgreSQL database or a complete managed-backup/point-in-time-recovery solution. Before real records are entered, the chosen database operator must:
- create encrypted database backups to a second school-controlled location;
- protect the backup encryption key separately from the backup file;
- define who performs backups and how often;
- restore a backup into a clean database and compare record counts/relationships;
- document what happens when the host or phone is unavailable.

A backup file without a successful restore test is not a proven recovery plan. The phone's local SQLite file is not the school's authoritative backup.

## Explicitly not completed by this runbook

- no host, DNS name, TLS certificate, production database or production secret has been provisioned;
- no actual Firebase administrator or staff account has been created;
- no real student, guardian, marks, fee, medical, or contact data has been loaded;
- no backup destination or restore drill has been completed;
- no signed production APK has been built or published from a verified permanent release key.

Do not declare the school app launched until these gates are evidenced.
