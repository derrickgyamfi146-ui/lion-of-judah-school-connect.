# Supabase migration

Status: Android identity and the backend's identity-subject provisioning code have been switched to Supabase in source. Production is NOT ready: the API, database, invitation user experience and release build still require verification.

## Supabase project

- Project URL: `https://iofpbswuowyujmgwxvds.supabase.co`
- Mobile publishable key: configured as public client configuration in the Flutter app.
- JWT signing: the project is configured for ECC P-256 (ES256).

The publishable key is intended for client apps. Never put a Supabase secret/service-role key or PostgreSQL password in Flutter, an APK, GitHub source, or chat.

## Backend JWT configuration

Set these values in the backend hosting provider's private environment settings:

- `AUTH_JWKS_URL=https://iofpbswuowyujmgwxvds.supabase.co/auth/v1/.well-known/jwks.json`
- `AUTH_ISSUER=https://iofpbswuowyujmgwxvds.supabase.co/auth/v1`
- `AUTH_AUDIENCE=authenticated`

The existing verifier accepts ES256 and RS256 and validates HTTPS, signature, issuer, audience, expiry, issued-at and subject. Keep TLS verification enabled and do not weaken these checks.

## Changes already committed

- Added the official `supabase_flutter` dependency and initialized Supabase using the project URL and publishable key.
- Replaced the Firebase Flutter identity adapter with a Supabase Auth adapter for email/password sign-in, registration, verified-email checks, session refresh and sign-out.
- Changed school API requests to use the current Supabase access token.
- Removed the Firebase identity adapter and Firebase package dependencies from the Flutter manifest and app bootstrap.
- Changed initial-admin and staff/guardian provisioning to accept Supabase Auth user UUIDs, with UUID validation. The commands now use `BOOTSTRAP_SUPABASE_USER_ID` and `PROVISION_SUPABASE_USER_ID`.
- Kept school role and membership authorization inside the trusted school API/database. A Supabase account alone does not create a school role.

## Required next steps

1. Finish and test the invitation UI for Supabase email confirmation. With email confirmation enabled, Supabase may return no session immediately after sign-up; the user must verify the email and then sign in before redeeming the one-time school invitation.
2. Configure Supabase Auth email/password and email confirmation. Do not allow public signup to assign school roles.
3. Apply the ordered PostgreSQL migrations in `backend/db/migrations/` to the Supabase database. Review the schema and RLS/grants carefully first; do not enter real student data until the API's authorization checks are deployed and verified.
4. Deploy the trusted API with the JWT values above and a protected PostgreSQL connection string. The app must use the API for school records; do not expose unrestricted tables or the service-role key to the mobile client.
5. Bootstrap the first school administrator using the trusted operator CLI and the administrator's actual Supabase Auth user UUID. Keep the activation code private and deliver it directly to the approved administrator.
6. Provision teacher, guardian and staff memberships using their actual Supabase Auth user UUIDs. Verify guardian-child links and teacher assignments separately; provisioning a membership does not create either relationship.
7. Run backend typecheck/tests, Flutter analyze/tests, build an APK, install it on a real Android phone, and test sign-in, email verification, token refresh, invitations, permissions, offline behavior and API failure handling.

## Build configuration

The Flutter app currently contains the Supabase project URL and publishable key as public defaults. The school API address is still supplied at build time as `SCHOOL_API_BASE_URL` and must be an HTTPS URL. Do not substitute the Supabase REST URL for the school API URL.

## Release blockers

- The Supabase invitation verification flow has not yet been demonstrated end-to-end in the running app.
- The backend and PostgreSQL schema have not been deployed and verified against this Supabase project.
- No production database connection, server secrets, backup/restore procedure or release-signed APK has been configured and tested.
- Existing Firebase user identities do not automatically become Supabase identities. Users must be created in Supabase Auth and provisioned using their Supabase UUIDs; do not reuse old Firebase UIDs.
- The school must approve the hosting and data-processing arrangement before real learner data is entered.

Do not claim the migration is production-complete or publish a replacement APK until every release blocker is cleared.
