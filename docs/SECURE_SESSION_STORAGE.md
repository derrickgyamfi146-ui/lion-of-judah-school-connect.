# Secure Session Token Storage

Status: secure storage adapter implemented; not yet connected to a live authentication provider.

## What is implemented

- `SessionTokens` holds a server-issued access token and optional refresh token. It does not contain a password.
- `SessionTokenStore` defines read, write and clear operations for the future authentication adapter.
- `FlutterSecureKeyValueStorage` connects the storage boundary to `flutter_secure_storage`.
- `SecureSessionTokenStore` writes the refresh token before the access token and treats a missing access token as signed out.
- Replacing a token pair first removes the old access token. If the replacement is interrupted, the app will not continue using the old access token with a partially updated refresh token.
- Unit tests cover read, write, clear, empty-token rejection and interrupted replacement.

## Android security configuration

The project uses `flutter_secure_storage ^10.3.4`. Its Android default uses RSA-OAEP to protect an AES-GCM storage key and AES-GCM to encrypt stored values. The package requires Android API 23 or newer. Do not enable biometric-only storage by default: a school user should not be locked out merely because a phone has no fingerprint sensor.

Before production release:
- Set the Android minimum SDK to at least 23.
- Disable Android automatic backup for the app, or explicitly exclude the secure-storage preferences from backup. Restoring encrypted preferences without the original Android Keystore key can make them unreadable.
- Initialize Flutter bindings before creating or using the storage adapter.
- Test install, app restart, OS update, app upgrade, device backup/restore and logout on real Android devices.
- Never log token values or put them in ordinary SQLite, source code, crash reports or analytics.

## Important limitations

This is only a secure storage component. It does not authenticate a user, issue tokens, refresh tokens, revoke sessions, validate token expiry, or connect the sign-in screen to a provider. The concrete authentication adapter must:
1. obtain tokens only from the trusted HTTPS authentication service;
2. validate the returned account and membership context;
3. save tokens through `SessionTokenStore`;
4. supply the access token to API requests without logging it;
5. refresh or revoke sessions according to the provider contract;
6. clear tokens on logout and when refresh proves the session invalid.

The app must not ship with fake credentials or a placeholder token. Real student data remains prohibited until the provider, backend deployment, authorization tests and school approval are complete.


## Latest integration status (2 December 2026)

A provider-neutral `SecureAuthRepository` now connects the token store to an injected `IdentityProviderSessionClient` and the school API. On sign-in it persists provider-issued tokens and then fetches the server-authorized account context. On refresh it rotates and stores the token pair before revalidating account context. On sign-out it clears local tokens even if remote sign-out fails. App-startup restoration now uses this repository path and validates the account with the server.

Automated CI currently passes Flutter analysis/tests, Android debug build, backend API checks, and PostgreSQL schema/security tests. However, no real identity provider has been selected or configured, and no production API is deployed. This adapter is not live authentication. Provider selection, native sign-in flow review, backend issuer/JWKS/audience configuration, real-device backup/restore tests, and school approval remain release blockers. In particular, do not use OAuth's deprecated password grant; if the selected provider requires browser-based Authorization Code with PKCE, redesign the current identifier/password form to use the provider's supported native-app flow. See [Identity Provider Integration and Release Gate](IDENTITY_PROVIDER_INTEGRATION.md).
