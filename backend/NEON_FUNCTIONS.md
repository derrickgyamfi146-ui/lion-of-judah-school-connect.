# Neon Functions API deployment

Status: **adapter code is being prepared; no Neon project, database, function, domain, secrets, or production records have been created.** A passing CI build does not mean this API is hosted.

## Why this entry point exists

Neon Functions accepts a web-standard Node.js HTTP handler. The entry point at `functions/schoolapi.ts` uses Neon's branch-injected pooled `DATABASE_URL`, Firebase JWT verification and the same `createUserDatabase` transaction/RLS adapter as the current Node service. All API routes continue to run through `src/server.ts`'s shared `route()` implementation. The original Docker/Node API remains available and unchanged.

The function does not accept database credentials from the Android app. It must use a dedicated runtime database login that can assume `school_app_api`, does not own protected tables, is not a superuser and has no `BYPASSRLS` privilege.

## Required sequence before any live school data

1. Obtain the school's approval for the provider, data-hosting region, data processing, access policy, retention and backup/recovery procedure.
2. Create a Neon project and a production branch in the approved region. Enable PostgreSQL so Neon injects the pooled `DATABASE_URL` into the function.
3. Apply all SQL migrations in `db/migrations/` in numeric order using a separate trusted schema-owner/operator connection. The current chain ends at `0017_fee_payment_reversals.sql`; verify the latest migration on the exact release commit before applying it.
4. Create/use a separate, restricted API runtime role. Verify `/ready` after the schema and role grants are in place.
5. Create the Firebase Authentication account for the school-approved first administrator. Obtain the exact Firebase UID. Run the trusted one-time bootstrap CLI from a secure operator environment as described in `../docs/INITIAL_ADMIN_BOOTSTRAP.md`. Neither the database-owner URL nor an operator secret belongs in source control, GitHub Actions variables, an APK or chat.
6. Deploy the function from this directory with the public Firebase JWT configuration. Neon supplies `DATABASE_URL` from the function's database branch; do not paste that connection string into deployment arguments.
7. Check `/health` and `/ready` on the generated function URL. Then set the GitHub Actions repository variable `SCHOOL_API_BASE_URL` to that exact HTTPS base URL and build the Android APK.
8. Test administrator sign-in, role separation, tenant separation, admission, attendance retry, parent links, offline behavior, app update, data backup and restoration with synthetic accounts before the school enters real learner records.

## Deploying the current entry point

From the `backend/` directory, after installing/authorizing the Neon CLI and linking the approved project/branch:

```sh
neon functions deploy schoolapi --src functions/schoolapi.ts \
  --env AUTH_JWKS_URL=https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com \
  --env AUTH_ISSUER=https://securetoken.google.com/lion-of-judah-school-connect \
  --env AUTH_AUDIENCE=lion-of-judah-school-connect \
  --wait
```

The command uploads code to the linked Neon branch and creates a hosted function. Do not run it against a school production branch until the owner/authorized operator has approved the account, region and hosting arrangement. The function slug `schoolapi` is deliberately short and stable.

## Free-plan constraints — important

Neon's published Free plan currently includes, per project, 100 compute-hours/month, 1 GB Postgres storage, 5 GB monthly public network transfer, scale-to-zero after five minutes idle and a six-hour instant-restore history window. Neon Functions has a free allowance of 1 million invocations, 10 active Capacity-Hours and 400 waiting Capacity-Hours/month. Quotas are enforced; reaching compute or transfer limits can suspend database compute and interrupt connections until the allowance resets or the plan changes.

These limits can change and are **not an unlimited or forever guarantee**. Free plan storage and restore history are not a substitute for independent encrypted backups and a tested recovery process. For a large school's learner, staff, attendance, results and fee records, measure actual usage and confirm the capacity and backup plan before production. Do not silently move the school to a paid plan.

## Operational safeguards and limitations

- This API adapter reuses the existing process-local rate limiter. Multiple function instances do not share its counters; configure and test a shared edge/API rate limit before a public pilot.
- The existing API has no complete user invitation, refresh-token rotation or immediate server-side session revocation system. Do not advertise those controls as implemented.
- Firebase authentication alone is not school access. The verified UID must be provisioned with an active school membership. Parent-child links require separate school verification.
- A green `/ready` only establishes database/schema/role readiness; it does not prove all app workflows, backup/restore, physical-device data migration or user acceptance.
- Neon Functions and the Postgres branch run in a selected region. The school must explicitly approve the region before student or staff information is stored there.
- This deployment path creates shared online services; it does not make all parts of the app work offline. Offline records still require end-to-end tests on physical devices.

## References

- Neon Functions deployment: https://neon.com/docs/cli/functions
- Neon Function environment variables: https://neon.com/docs/compute/functions/environment-variables
- Neon Free plan limits: https://neon.com/docs/introduction/plans
