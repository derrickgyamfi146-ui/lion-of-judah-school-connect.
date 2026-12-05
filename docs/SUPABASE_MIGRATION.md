# Supabase migration plan

Status: provider migration in progress. Do not use this as a production deployment guide until the release gates below pass.

## Project connection

The Supabase project URL is `https://iofpbswuowyujmgwxvds.supabase.co`. The mobile publishable key is public client configuration; it is not a database password and cannot replace a trusted API credential. Never place a Supabase secret/service-role key or PostgreSQL password in Flutter, GitHub source, an APK, or chat.

## JWT verification for the existing trusted API

The existing API verifier already accepts ES256 and RS256 and checks expiry, issued-at, subject, issuer and audience. For this Supabase project, configure the API runtime with:

- `AUTH_JWKS_URL=https://iofpbswuowyujmgwxvds.supabase.co/auth/v1/.well-known/jwks.json`
- `AUTH_ISSUER=https://iofpbswuowyujmgwxvds.supabase.co/auth/v1`
- `AUTH_AUDIENCE=authenticated`

Keep TLS verification enabled. Verify a real Supabase-issued access token against these exact values before connecting the mobile app. Do not weaken algorithm, issuer, audience, expiry or subject checks.

## Required migration work

1. Replace the Flutter Firebase identity adapter with a Supabase Auth adapter using the official `supabase_flutter` SDK. Preserve the existing `IdentityProviderSessionClient` contract, secure token storage, invitation flow and school API calls.
2. Configure Supabase Auth email/password and email verification. Keep public school-role assignment disabled: signing up must not grant a school role.
3. Update the trusted API provisioning tools and invitation lifecycle so identity subjects are Supabase Auth user UUIDs, not Firebase UIDs. Keep administrator approval, one-time invitations, guardian-child verification and teacher assignments server-controlled.
4. Apply the ordered PostgreSQL migrations in `backend/db/migrations/` to the Supabase database, then apply the Supabase-specific runtime-role grants and verify the existing API role can use the schema without owning protected tables or bypassing RLS.
5. Configure the API's PostgreSQL connection from the Supabase dashboard using a protected server-side connection string. Never use the mobile publishable key as a PostgreSQL credential.
6. Run the full PostgreSQL migration/security tests, API tests, Flutter tests and real-device sign-in/refresh/offline tests before using real student data.

## Important architecture boundary

The mobile app must call the trusted school API for school records. Do not point the app directly at unrestricted tables or put a service-role key in the app. Supabase Auth provides identity; the existing school API and database policies provide school membership and role authorization. Supabase Auth alone does not create a school administrator or authorize parents and teachers.

## Current release blockers

- The mobile application still imports Firebase packages and uses the Firebase adapter.
- The invitation and provisioning documentation/CLI still refer to Firebase identity.
- The trusted API and PostgreSQL schema are not deployed.
- No production database connection, server secrets, backup/restore procedure or release-signed APK is configured.
- The school must approve the hosting and data-processing arrangement before real learner data is entered.

Do not remove the Firebase configuration or publish a replacement APK until the Supabase adapter and invitation/provisioning migration are implemented and tested together. Do not claim the provider switch is complete before those checks pass.
