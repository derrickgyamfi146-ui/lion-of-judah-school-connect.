# Deploying the School Connect API container

Status: deployment packaging only. **No host, production database, domain, secrets or running service are configured.** Building this image does not publish the API or make the app live.

## What the image does

- Builds TypeScript into JavaScript in a separate build stage.
- Runs on Node.js 22 with production dependencies only.
- Runs as the unprivileged `node` user.
- Includes only the compiled API. SQL migrations and the one-time database-owner bootstrap CLI are intentionally not shipped in the runtime image.
- Exposes port 8080 inside the container.
- Provides `/health` for process health and `/ready` only when PostgreSQL is reachable, the latest required school tables and identity resolver exist, the runtime login can assume `school_app_api`, neither role is superuser or has `BYPASSRLS`, neither role owns protected school tables, and row-level security is enabled on every protected table.
- Does not contain database passwords, Firebase service-account keys or any other environment secrets.

## Build locally or in a trusted build service

From the repository root:

```sh
docker build -t lion-of-judah-school-connect-api:latest ./backend
```

The CI workflow now builds this image after TypeScript type-checking and backend tests. CI uses synthetic data and does not publish an image.

## Required production configuration
Before a signed production release can be published, configure these repository variables only after the evidence exists:

- `SCHOOL_LOCAL_DATA_ENCRYPTION_VERIFIED=true` — the complete on-device database is encrypted and the migration/key-recovery/upgrade tests have passed.
- `SCHOOL_BACKUP_RESTORE_VERIFIED=true` — database and device backup/restore have been rehearsed successfully.
- `SCHOOL_DATA_PROCESSING_APPROVED=true` — the school has formally approved production processing of learner and staff data.

The workflow fails closed when any variable is missing or is not exactly `true`. Do not set a variable merely to bypass the release check.


Supply these values through the host's protected environment/secret manager, not as Dockerfile build arguments and not inside GitHub:

- `DATABASE_URL`: PostgreSQL connection string for the restricted API login.
- `AUTH_JWKS_URL`: Firebase token public-key endpoint:
  `https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com`
- `AUTH_ISSUER`: exact issuer:
  `https://securetoken.google.com/lion-of-judah-school-connect`
- `AUTH_AUDIENCE`: `lion-of-judah-school-connect`
- `ADMIN_ACTIVATION_PEPPER`: protected secret of at least 32 random bytes, used to HMAC the short first-administrator PIN. It must exactly match `BOOTSTRAP_ADMIN_ACTIVATION_PEPPER` when the trusted bootstrap CLI runs. For the Cloudflare Worker, set it with `wrangler secret put ADMIN_ACTIVATION_PEPPER`.
- `PORT`: optional, default 8080.
- `DB_POOL_SIZE`: optional, default 5.
- `DB_SSL`: keep unset or set to a value other than `false` in production so certificate verification remains enabled.

The API login must be a separate non-owner role that is a member of `school_app_api`. It must not own protected tables, be superuser, or have `BYPASSRLS`. Never use the schema-owner/migration account as the API's `DATABASE_URL`.

## Database setup order

1. Provision a protected PostgreSQL database and TLS connection.
2. Apply every migration in `backend/db/migrations/` in numeric order using a trusted migration/owner account. The current chain on this feature branch runs from `0001_core_school_schema.sql` through `0021_secure_student_user_links.sql`, including the timetable/calendar and secure student-account-link migrations. Apply every migration present on the exact release commit in numeric order; never stop at `0019`. Do not run migrations automatically on every API restart.
3. Configure the API login as a member of `school_app_api`, with no table ownership, superuser or RLS-bypass rights.
4. Configure the same protected activation pepper for the API and trusted bootstrap environment, then run the one-time initial school administrator CLI from the source checkout using a separate, temporary schema-owner connection. It creates a pending administrator membership, generates an eight-digit 48-hour PIN, stores only its keyed HMAC digest, and prints the PIN once for private delivery. Follow `docs/INITIAL_ADMIN_BOOTSTRAP.md`; do not put the bootstrap connection in the API container.
5. Store the normal API database URL and Firebase JWT settings in the host's secret manager.
6. Start the container and require `/ready` to return healthy before connecting the Android app.
7. Configure the Android build with the real HTTPS API base URL using `--dart-define=SCHOOL_API_BASE_URL=https://your-approved-api-host`. Do not use a plain HTTP address for a public deployment.

## Network and operational safeguards

- Put the API behind a trusted HTTPS reverse proxy or hosting gateway. Do not expose the container's plain HTTP listener directly to the public internet.
- Add shared gateway/reverse-proxy rate limits. API in-process limits are not sufficient for multiple replicas.
- Restrict database network access to the API and migration operators.
- Store backups outside the database host and rehearse restoration before real school data is entered.
- Monitor readiness, API errors, disk capacity, database capacity, backup freshness and restore results.
- Have the school approve data retention, administrator access, incident response and account recovery.
- Test login, role boundaries, cross-school isolation, attendance retries, app upgrade and device-loss procedures against the deployed host.

## Free hosting limitation

A Docker image is a portable package, not a hosting service. It still needs an always-available machine and PostgreSQL database. This repository does not select or activate a paid provider, add billing, or promise that a free host will be unlimited or available forever. If no continuously available host is approved, records can remain local drafts, but shared multi-device school data cannot be promised.

## Optional Cloudflare Workers + Hyperdrive evaluation

An isolated Worker entry point is available at `backend/worker/worker.ts`. It reuses the existing REST routes and JWT verifier, and uses a new `pg.Client` for each request through a Cloudflare Hyperdrive binding. The existing Node/Docker service remains unchanged.

This is an **evaluation template only**:
- `backend/wrangler.jsonc` contains an all-zero placeholder Hyperdrive ID and `workers_dev` is disabled. Replace the ID only after an approved Hyperdrive connection exists.
- The Hyperdrive connection must use a dedicated database login that is a member of `school_app_api`, not the schema owner, table owner, superuser or an RLS-bypass role.
- Supply `AUTH_JWKS_URL`, `AUTH_ISSUER`, `AUTH_AUDIENCE` and `ADMIN_ACTIVATION_PEPPER` as protected Worker settings/secrets. Do not write secrets to this repository or the APK.
- Add shared edge-level rate limiting. The API's in-memory limiter is isolate-local and is not a global limit across Worker instances.
- Cloudflare Workers Free currently has a 10 ms CPU limit per HTTP request. Profile token verification and larger attendance payloads against this limit before considering a pilot. A Worker that regularly exceeds its CPU allowance is not an acceptable school API.
- Neon Free currently has low storage, compute and network quotas, scales compute to zero after inactivity and offers only a short restore window. It is not a substitute for independent encrypted off-site backups and a rehearsed recovery process.
- Test database wake-up, connection recovery, role isolation, tenant isolation, idempotency, rate limiting, concurrency, CPU use, backup and restore using synthetic data only.

CI type-checks and tests the Hyperdrive transaction adapter and runs a Wrangler dry-run bundle. It does not create a Hyperdrive resource, connect a database, upload secrets, deploy a Worker, configure DNS or approve a data-hosting region.
