# Identity Provider Integration and Release Gate

Status: Firebase Authentication email/password adapter is implemented and wired in the Android app. The Firebase project configuration is present, but production sign-in is not ready until Email/Password is enabled in Firebase, approved staff accounts are provisioned, and a compatible HTTPS school API is deployed and configured.

## Selected identity provider

The mobile app currently uses the official Firebase Authentication Android SDK with email/password sign-in. The app does not offer public account creation. School staff accounts must be created and approved by an authorized school administrator. Firebase proves the user's identity; the school API remains responsible for school membership and permissions. Before launch, verify Firebase Authentication Email/Password is enabled for the configured Firebase project and review the free-plan quotas and terms.

## Components already implemented

- `IdentityProviderSessionClient` defines the provider boundary for sign-in, refresh-token exchange, and sign-out.
- `SecureAuthRepository` stores provider-issued tokens through `SessionTokenStore`, then asks the school API for the authoritative account and membership context.
- `createSecureSchoolApiClient` obtains the bearer token from secure storage for API requests.
- Startup restoration revalidates the account with the school API; it does not trust a locally cached role.
- Unit tests cover token persistence, token rotation, server account validation, sign-out cleanup, and missing sessions.

These components are not a provider implementation. The Firebase Android app configuration is included, but no production school API endpoint, issuer/JWKS/audience configuration, backend secrets, or approved staff credentials are configured.

## Mandatory provider evaluation

Before selecting a provider, compare:

1. **No unavoidable subscription:** the required sign-in, refresh, user administration, and revocation features must fit a genuinely free operating model or be self-hosted using school-controlled resources. Check quotas, inactivity suspension, user limits, and future pricing changes.
2. **Standards and mobile support:** documented OpenID Connect support, official Flutter/Android SDK or a documented native-app flow, PKCE support where applicable, and stable issuer/JWKS metadata.
3. **Token validation compatibility:** issuer and audience values that the backend can validate; signed JWT access tokens using the backend's permitted RS256 or ES256 algorithms; stable, non-empty subject identifiers.
4. **Short-lived access tokens:** access JWTs must meet the backend's 15-minute maximum token-age policy. The provider must support refresh and safe token rotation.
5. **Revocation and account disabling:** administrators need a documented way to disable accounts and revoke refresh sessions. The API's short access-token lifetime limits, but does not eliminate, the period before a revoked access JWT expires.
6. **Data control and export:** the school must be able to export or migrate user identities and understand where identity data is stored.
7. **Recovery and support:** password reset/account recovery, administrator access recovery, auditability, and a plan for a lost phone.

Do not choose a provider solely because it advertises a free tier. Recheck its current terms and quotas before deployment; never assume free service is guaranteed forever.

## Native mobile sign-in security

Do not implement the deprecated OAuth Resource Owner Password Credentials (password) grant, scrape a provider's login page, or send a user's password to the school API.

The current app sign-in form and `IdentityProviderSessionClient.signIn(identifier, password)` contract assume a provider SDK that explicitly supports secure credential sign-in. If the selected provider requires the recommended browser-based OpenID Connect Authorization Code flow with PKCE, redesign the sign-in UI and adapter to launch the provider's system-browser/app-authentication flow instead of collecting the provider password inside this app. Never embed a client secret in the APK. A native app is a public client.

The provider adapter must:
- use the provider's official supported mobile flow over HTTPS;
- validate the authorization response/state/nonce and PKCE verifier as required by that flow;
- return only provider-issued tokens, never locally generated tokens;
- never log passwords, authorization codes, access tokens, or refresh tokens;
- preserve refresh-token rotation semantics and replace the stored token pair safely;
- clear local tokens when the provider definitively reports an expired/revoked session;
- retain a still-valid stored session after temporary network failures so the user can retry;
- perform provider logout/revocation where supported, while always clearing local tokens.

## Backend configuration required

Before a real account can enter the school app, an operator must configure and verify all of the following outside the mobile source code:

- HTTPS identity issuer and JWKS URL;
- expected JWT audience;
- identity-provider client/application registration and exact redirect URI, if applicable;
- backend environment variables and secret storage;
- mapping from the provider's stable `sub` claim to `user_accounts.identity_subject`;
- school account and membership provisioning workflow;
- production HTTPS API base URL;
- short-lived access-token and refresh/revocation policy;
- server-side rate limiting, operational monitoring, backups, and incident/recovery procedures.

The backend must verify signature, issuer, audience, expiry, subject, and the configured token-age policy before resolving a local school account. The school API—not the provider's profile fields and not the mobile client—decides whether the account has an active school membership and what school data it may access.

## Acceptance tests before real student data

- Valid provider login yields a token accepted by the deployed API.
- Wrong credentials and disabled provider accounts are rejected without revealing sensitive account details.
- Invalid issuer, audience, signature, algorithm, expiry, missing subject, and stale access token are rejected.
- Refresh rotates tokens; a replayed/revoked refresh token cannot silently restore the session.
- A provider outage does not erase a still-valid local token pair.
- Logout clears local tokens even if remote logout fails.
- Disabling a school account or membership prevents protected API reads and queued writes.
- Cross-school, unassigned-teacher, and unverified-guardian access tests pass against the production-equivalent database/API.
- Android backup/restore, app upgrade, device-loss revocation, and account recovery are tested on real devices.

Use fictional accounts and records until the school has approved the provider, hosting, privacy/data handling, backups, and access-control operations. This checklist is a release gate, not evidence that production infrastructure exists.
