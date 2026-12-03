# Android secure-storage key and backup review

**Status: review note / test plan only. No production settings changed.**

## What is in the current app

- `mobile/pubspec.yaml` depends on `flutter_secure_storage: ^10.3.4`.
- `FlutterSecureKeyValueStorage` in `mobile/lib/auth/session_token_store.dart` currently creates `const FlutterSecureStorage()` with the package defaults.
- The offline student-registration draft repository generates a 32-byte key using `Random.secure()`, stores its Base64 value through that secure-storage interface, and encrypts each draft with AES-GCM.
- The local database is still ordinary SQLite, schema version 16. The SQLCipher work on this branch is only an isolated POC.

## Android restore hazard

Android Auto Backup includes shared preferences and app databases by default for apps targeting API 23 or later. The default for `android:allowBackup` is `true` when it is not explicitly set. Android Keystore private key material is device-bound and is not restored as an ordinary app file.

The `flutter_secure_storage` Android documentation warns that restoring its encrypted shared-preference values without the original Keystore key can produce a `Failed to unwrap key` error. Its version 10 changelog also documents that `resetOnError` became `true` by default and may be set to `false`.

Sources:
- https://developer.android.com/identity/data/autobackup
- https://pub.dev/packages/flutter_secure_storage
- https://pub.dev/packages/flutter_secure_storage/versions/10.3.4/changelog

## Repository-specific gap

The `mobile/` directory currently has Flutter source but no checked-in Android application manifest or backup-rule XML. CI generates the Android wrapper during builds. Therefore the repository does not yet make an explicit, reviewable backup or device-transfer decision for secure-storage preferences and local school data.

## Required decisions before SQLCipher production use

1. Choose whether app data should be excluded from backup or whether a separately designed, authenticated recovery process will restore the database key on a replacement device. Do not assume that copying the secure-storage preference file also copies the Keystore key.
2. For Android 11 and below, define and test `fullBackupContent` rules. For Android 12 and above, define and test `dataExtractionRules` for both cloud backup and device-to-device transfer. Android documentation notes that `allowBackup=false` may not disable device-to-device transfer on every manufacturer.
3. Identify the exact secure-storage preference namespace used by the pinned plugin version. Exclude device-bound secure-storage data from backup unless a supported key-recovery design explicitly handles it.
4. Ensure a missing or unreadable SQLCipher key never causes the app to create a new empty school database over the old encrypted database. Keep all source, temporary, encrypted, and backup files for recovery investigation.
5. Define what happens to unsynced offline attendance, results, fee drafts, and student-registration drafts when a device is lost or replaced. If the key cannot be recovered, show a clear blocked/recovery state rather than silently discarding records.
6. Test on physical Android 14 devices and the minimum supported Android version: app update-over-install, same-device restore, device-to-device transfer, fresh install, secure-storage errors, key loss, and interrupted database migration.
7. Do not enable production SQLCipher until the school has a tested and documented answer for backup, restore, and lost-device recovery.

## Isolated Android POC test

`mobile/tooling/sqlcipher_poc/integration_test/secure_storage_key_test.dart` uses a randomly generated synthetic 256-bit value and `flutter_secure_storage 10.3.4` with `AndroidOptions(resetOnError: false)`. It checks write/read across two plugin objects in one installation, deletion, and that reading a missing key returns null.

This does **not** prove survival after process death, device reboot, app reinstall, Google backup restore, device-to-device transfer, Keystore invalidation, or hardware-backed key storage. The CI emulator is not a substitute for physical-device restore testing.

## Explicitly unchanged

- No production dependency was added.
- No production Android manifest or backup rules were added.
- No application ID, signing key, release artifact, or existing SQLite database was changed.
- No real student or school data was used.
