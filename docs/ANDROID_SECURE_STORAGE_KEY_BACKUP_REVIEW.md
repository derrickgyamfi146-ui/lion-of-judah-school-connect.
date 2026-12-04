# Android secure-storage key and backup review

**Status: review and release gate. No production backup rules or recovery service are configured.**

## Current application behavior

- The Android app pins `flutter_secure_storage: ^10.3.4` in `mobile/pubspec.yaml`.
- `FlutterSecureKeyValueStorage` in `mobile/lib/auth/session_token_store.dart` is shared by the authentication token store and encrypted student-admission draft repository.
- On Android, the plugin's default storage uses AES-GCM with a key protected by Android Keystore.
- The app now constructs the production adapter with `AndroidOptions(resetOnError: false)`. This prevents the plugin from silently resetting the encrypted preference store when it cannot unwrap a key. Storage errors surface to the caller instead.
- Student-admission drafts use a separate random 256-bit AES-GCM key in secure storage. The local SQLite table holding their ciphertext is still part of the version-16 plaintext database.

## Android backup and Keystore hazard

Android Auto Backup is enabled by default for apps targeting API 23 or higher unless the manifest explicitly changes `android:allowBackup`. For Android 12 (API 31) and later, Android also supports `dataExtractionRules` to control cloud backup and device-to-device transfer; Android notes that setting `allowBackup=false` may not disable device-to-device transfer on every manufacturer.

The encrypted preferences written by `flutter_secure_storage` may be copied by backup while the Android Keystore private key used to unwrap their data is not transferable as an ordinary app file. Restoring those values on a replacement device can therefore produce a Keystore unwrap error. With the plugin default `resetOnError: true`, an unwrap error can trigger an automatic reset of the secure-storage values. The app now sets `resetOnError: false` so such errors surface instead of silently erasing stored keys. This is a fail-closed behavior, **not a key-recovery solution**: affected values may remain inaccessible until an approved recovery process exists.

Sources:
- Android Auto Backup and device-transfer rules: https://developer.android.com/identity/data/autobackup
- `flutter_secure_storage` 10.3.4 changelog, including `resetOnError`: https://pub.dev/packages/flutter_secure_storage/versions/10.3.4/changelog
- `flutter_secure_storage` Android backup and encryption guidance: https://pub.dev/documentation/flutter_secure_storage/10.3.4/

## Repository-specific gap

The `mobile/` directory contains Flutter source but does not contain a checked-in generated Android application manifest or `res/xml` backup-rule files. CI generates the Android wrapper during builds. Consequently, this repository does not yet contain a reviewable, tested decision for cloud backup and device-to-device transfer of:
- secure-storage shared preferences holding session tokens and draft-encryption keys;
- the SQLite database and its WAL/SHM sidecars;
- temporary migration files and retained plaintext recovery copies.

Do not assume that `allowBackup=false` alone is sufficient on every Android 12+ device. The exact plugin preference namespace and file name must be confirmed against the generated app and pinned plugin version before writing exclusions.

## Required decisions before whole-database SQLCipher production use

1. School management must choose between excluding device-bound secrets/data from backup and implementing a separately protected recovery design for database keys. Do not copy the database and its recovery secret into the same backup location.
2. Define and test `fullBackupContent` rules for Android 11 and below, and `dataExtractionRules` for cloud backup and device-to-device transfer on Android 12 and above.
3. Identify the exact shared-preference storage file used by the pinned plugin. Exclude device-bound secure-storage material from backup unless a tested recovery design explicitly supports its transfer.
4. Ensure a missing or unreadable SQLCipher key never causes the app to create a new empty database over the existing encrypted database. Preserve all candidate/source files and pending operations while the app presents a locked recovery state.
5. Define what happens to unsynced attendance, fee, results and admission work when a device is lost or replaced. If a key cannot be recovered, do not silently discard or overwrite ciphertext.
6. Test on physical Android 14 devices and the minimum supported Android version: app update-over-install, fresh install, same-device restore, cloud restore, device-to-device transfer, secure-storage errors, key loss and interrupted migration.
7. Rehearse a complete backup and restore using the school-approved recovery procedure, with the recovery secret held separately under an accountable custody process.

## Existing test evidence

- `poc/sqlcipher_schema_poc/integration_test/secure_storage_key_test.dart` stores a random synthetic 256-bit key and reads it through a second plugin object within the same emulator installation.
- `poc/sqlcipher_schema_poc/integration_test/key_loss_after_backup_recovery_test.dart` simulates key unavailability after the original file has moved to backup and verifies that the original is restored.
- `mobile/test/data/encrypted_student_registration_draft_repository_test.dart` verifies that a missing or malformed draft key blocks reads while encrypted draft rows remain in SQLite.

These tests do **not** prove Keystore recovery after reinstall, backup restore, device-to-device transfer, hardware-backed key behavior or production key rotation. An emulator is not a substitute for physical-device backup/restore testing.

## Explicitly unchanged

- No production Android manifest or backup-rule XML has been added.
- No Cloud Backup or device-transfer policy has been silently chosen.
- No production SQLCipher database driver, startup migration, app ID, signing identity or release artifact has changed.
- No real school data or production database key has been used.
