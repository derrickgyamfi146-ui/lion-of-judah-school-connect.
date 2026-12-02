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
