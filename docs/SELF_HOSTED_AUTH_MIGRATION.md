# Self-hosted authentication migration

Status: approved technical direction for the school app; implementation is in progress. This document does not claim that Firebase has already been removed or that the replacement is deployed.

## Decision

Replace Firebase Authentication with a school-controlled authentication service in the existing backend. Keep PostgreSQL as the source of truth for accounts, school memberships, roles and access. The Android app and future website will use the same HTTPS API.

Do not add a second identity provider, public self-registration, shared passwords, or a role selector that grants permissions.

## Target sign-in design

1. The school administrator creates or invites an account through an authenticated, audited admin workflow.
2. The account is tied to a verified school membership. Student accounts are linked only to an existing student record by an authorized school administrator.
3. The user signs in with their approved account identifier and password over HTTPS.
4. The backend verifies the password using a modern memory-hard password hash (prefer Argon2id; if the deployment runtime cannot support it safely, document and test a suitable maintained alternative such as scrypt). Passwords are never stored or logged in plain text.
5. The backend issues a short-lived access token and a rotating, opaque refresh token. Only a cryptographic hash of each refresh token is stored in PostgreSQL. Refresh tokens are single-use, rotated on refresh, and revocable by the user or school administrator.
6. Every protected request validates the access token and checks current account/session and school membership status. The client never supplies trusted role or school membership claims.
7. Android stores tokens only in OS-backed secure storage. Logout revokes the refresh session and clears local session tokens. Password reset and account recovery require a school-approved, auditable process.
8. Login, password reset, refresh, invitation acceptance and recovery endpoints have rate limits, generic failure messages, audit events and abuse monitoring.

## Required database work

Add a migration for:
- credential records keyed to user accounts, with unique normalized login identifiers and password hash metadata;
- refresh sessions with hashed token, expiry, rotation/revocation timestamps, device/session label and account foreign key;
- one-time, expiring password-reset challenges stored as hashes;
- audit events for credential and session lifecycle changes.

Constraints:
- Never store passwords, raw refresh tokens, reset tokens or activation secrets in database logs or audit payloads.
- Enforce unique normalized identifiers and safe account status transitions.
- Revoke all active refresh sessions when an account is disabled or credentials are reset.
- Keep school membership and role approval separate from identity creation.
- Do not allow an email address alone to create a school membership.

## Required API work

Implement and test:
- POST /v1/auth/login
- POST /v1/auth/refresh with refresh-token rotation and reuse detection
- POST /v1/auth/logout
- authenticated session listing/revocation for the account owner and authorized school administrators
- invitation acceptance without a third-party identity provider
- school-controlled password reset/recovery
- account provisioning and credential reset for the first school administrator through the existing trusted, one-time operator bootstrap process

Access-token validation must use a server-only signing key, a fixed algorithm, issuer, audience, expiry, issued-at and token identifier. Do not accept unsigned tokens, algorithm negotiation, arbitrary key URLs, or client-supplied identity claims. The signing key must be generated and held in the hosting provider's secret manager, rotated with a documented overlap procedure, and never included in the APK or repository. Refresh-session state must be checked server-side so revoked sessions cannot continue refreshing.

## Required Android work

- Replace the Firebase identity-provider adapter with an HTTPS school-auth API adapter.
- Preserve the existing AuthRepository, AuthSessionController and OS secure token-store boundaries where practical.
- Replace Firebase email verification in invitations with the school's approved invitation/recovery process.
- Update invitation UI copy, error handling and tests.
- Remove Firebase Auth/Core packages, initialization, platform configuration and generated Firebase files only after the replacement adapter is wired and all app entry points compile.
- Keep offline data access limited to the last authorized local cache; offline mode must not issue or refresh credentials.

## Required security tests before cutover

- Correct password succeeds; wrong password and unknown identifier return the same public error.
- Disabled, suspended, pending and revoked accounts cannot authenticate.
- Password hashes are salted and use the approved algorithm and parameters.
- Access tokens with wrong signature, issuer, audience, algorithm, expiry, missing claims or altered subject are rejected.
- Refresh token rotates exactly once; replay of an old token revokes the token family.
- Logout and administrator revocation prevent refresh; expired sessions are rejected.
- Login, refresh, invitation and recovery endpoints enforce rate limits.
- Cross-school membership isolation remains enforced by existing server/database authorization.
- Student accounts cannot be self-created or linked using an admission number alone.
- No password, raw token or recovery secret appears in logs, test output, analytics or audit metadata.
- Android secure storage survives ordinary app restarts and clears on logout; app upgrades preserve unrelated offline records.

## Migration and cutover order

1. Implement database migration and backend authentication endpoints while Firebase remains available for the current test branch.
2. Add backend unit, integration and database tests, including token rotation, revocation, rate limits and recovery.
3. Implement the Flutter adapter and invitation flow against the new API; keep Firebase as a temporary build dependency until no app entry point references it.
4. Run all CI checks and test on a real Android device against a non-production database.
5. Provision the first administrator using the trusted bootstrap process; verify recovery and session revocation.
6. Remove Firebase initialization, dependencies, configuration files and Firebase-specific documentation.
7. Deploy the API and database with server-side secrets; configure the Android app with the approved HTTPS API URL.
8. Only after school approval, backup/restore rehearsal and security review, move real school users and records. Do not migrate or import real student data before approval.

## Hosting and cost

Self-hosted authentication removes the Firebase dependency; it does not remove the need for an always-available HTTPS server, a PostgreSQL database, backups, monitoring and secret management. A free tier may have limits or change. The school must approve the host, data region, operating cost and backup plan before production data is stored.

## Current state at the time of this decision

- The backend currently verifies Firebase-issued JWTs through a remote JWKS endpoint.
- The Flutter app currently depends on firebase_core and firebase_auth; invitation registration and email verification use Firebase.
- The app already has generic authentication repository/session boundaries and OS-backed secure token storage that can be reused.
- PostgreSQL school accounts and memberships already exist, but the new password credentials and refresh-session tables/endpoints do not yet exist.
- Firebase is therefore NOT removed yet. Do not build or distribute a school production release until this migration, deployment and security verification are complete.
