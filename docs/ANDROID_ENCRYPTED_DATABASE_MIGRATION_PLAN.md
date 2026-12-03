# Android encrypted local database migration plan

**Status: design only — not implemented.** This plan protects existing installs and pending offline work. It must be reviewed and tested on Android before any production database change.

## Current state

- The app uses `sqflite` with database file `lion_school_connect.db`, schema version 16.
- That database contains school caches and locally queued attendance, fee, and result work. These tables are not encrypted as a complete database.
- Student-registration draft payloads are separately AES-GCM encrypted, but table metadata and the other local records remain readable from the ordinary SQLite file.
- The app uses `flutter_secure_storage` already. It is a possible place to store a random database key, subject to Android Keystore and backup/restore tests.
- Existing installs may already have a version-16 plaintext database. An update must not delete it or require uninstalling the app.

## Package compatibility investigation

The app declares Dart `>=3.6.0 <4.0.0` and currently depends on `sqflite: ^2.4.2`.

The `sqflite_sqlcipher` package offers an sqflite-like API and SQLCipher 4.x. Versions 3.3.0, 3.4.0, and 3.4.1 are listed with a Dart 3.3 minimum for 3.3.0 and Dart 3.9 for 3.4.x. The 3.4.0 changelog raises the minimum Flutter version to 3.35 to support Android SDK 36. The app's CI uses the moving Flutter stable channel, so the exact CI Flutter/Dart/Android SDK versions must be pinned or recorded before choosing a package version. The 3.3.0 line may fit the declared Dart floor, but it must not be assumed to work with the generated Android SDK/Gradle setup. The package is MIT-licensed. Its documentation also requires an Android ProGuard keep rule for `net.sqlcipher.**` in release builds.

References:
- https://pub.dev/packages/sqflite_sqlcipher
- https://pub.dev/packages/sqflite_sqlcipher/changelog
- https://pub.dev/packages/sqflite_sqlcipher/license

**No package version is selected or added yet.** Do not add the latest package blindly or raise the app's minimum Dart version solely to satisfy it.

## Required migration design

1. **Keep the same Android identity.** Preserve application ID `gh.lionofjudah.lion_of_judah_school_connect`, existing signing key, database filename, and normal update-over-install path.
2. **Create a separate migration state record.** Record the migration phase and format version in secure storage. The app must be able to distinguish not-started, copying, verified, and complete states after a crash.
3. **Generate a strong random database key.** Generate 256 random bits using a cryptographically secure source. Store only the key in Android-backed secure storage; never hard-code it, put it in Dart source, logs, GitHub, the APK, or derive it from a short PIN.
4. **Preserve the plaintext source.** Do not overwrite or delete the existing SQLite file during conversion. Create a separate encrypted temporary database in the app-private directory.
5. **Copy all content safely.** Preserve every table, row, index, constraint, metadata value, and queued operation. Include preview tables and encrypted registration drafts; do not silently discard records because they look like test data.
6. **Handle SQLite sidecar files.** Ensure the source database is closed cleanly and its WAL/checkpoint state is handled before copying. Never copy only the main file while writes may still be pending in WAL.
7. **Verify before switching.** Reopen the encrypted copy using the new key; compare table names and row counts; run `PRAGMA integrity_check` and `PRAGMA foreign_key_check`; validate pending outbox and draft IDs and payloads; run repository tests against the encrypted database.
8. **Switch atomically.** Only after successful verification, close all handles and atomically promote the encrypted file. Keep the original plaintext database as a recoverable backup until a later successful app start and an explicit retention policy permits removal.
9. **Recover from interruption.** On restart, inspect the migration marker and file state. Resume or roll back safely. Never treat a missing key or corrupt encrypted file as permission to create an empty database over existing records.
10. **Protect the key lifecycle.** Test app restore to a new device, Android backup behavior, secure-storage key loss, device lock changes, and app reinstall. Define a recovery route before relying on encrypted local-only drafts. If the only key is lost, local-only data may be permanently unrecoverable.
11. **Test real Android devices.** Test Android 14 and the minimum supported Android version, low storage, force-stop during each migration phase, power loss, app update-over-install, shared-device account switching, sign-out, and pending offline work.
12. **Release only after evidence.** Require green Flutter analysis/tests, a release APK build with SQLCipher keep rules, migration instrumentation tests, and a documented backup/restore and recovery drill.

## Explicit release blockers

- No encrypted database migration has been implemented or run.
- No SQLCipher dependency has been added to the production app.
- No claim may be made that the current offline database is encrypted.
- Do not put real student records in the app until encrypted storage, identity/role controls, backup/restore, and shared-device behavior have been independently reviewed.
- Do not change the app ID, signing key, or require uninstalling to apply this migration.
- Do not enable Firebase billing or use a paid/expiring hosting service as part of this work.