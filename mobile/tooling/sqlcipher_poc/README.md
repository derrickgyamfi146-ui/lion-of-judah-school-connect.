# Isolated Android SQLCipher and secure-key-storage proof of concept

**Not production code. Do not import this package into the school app.**

This separate Flutter package validates selected Android library behaviours without changing the production app's dependency graph, database, signing identity, or update path. All records and keys created by these tests are synthetic.

## Verified test scope

The Android integration suite covers:

- encrypted database close/reopen persistence;
- rejection of a wrong SQLCipher key;
- rejection by ordinary SQLite of an encrypted database;
- rejection by SQLCipher of an ordinary plaintext database;
- full synthetic export with tables, rows, indexes, triggers, views, foreign keys, queued-work payloads, and SQLite header metadata;
- integrity and foreign-key checks on the exported database;
- a 256-bit random test key saved and read using the same pinned `flutter_secure_storage 10.3.4` dependency as the production app;
- reading the stored test key from a newly created storage object, and confirming that an absent key remains absent;
- a persistent migration journal written to Android secure storage;
- simulated process stops after the journal write, after moving the original database to backup, and after promoting the encrypted candidate;
- recovery after an interrupted rollback;
- restoration of the original database path if the key becomes unavailable after the original has been moved to backup;
- refusal to switch when the staged copy does not verify, while preserving the source and staged files;
- retention of the original plaintext database as a backup after successful promotion.

The file-promotion tests use small text marker files to model the original and encrypted candidate. They exercise the same-directory rename and recovery state machine, **not actual SQLCipher database promotion**. The full-export test separately verifies SQLCipher encryption and schema/data export. Neither is a production migration.

## Run on Android

From this directory:

```sh
flutter pub get
flutter test integration_test -d <device-id>
```

The GitHub Actions workflow runs static analysis on `lib/` and `integration_test/`, then runs the suite on an Android API 30 emulator. The emulator result verifies plugin/API behaviour in that environment only; it does not prove hardware-backed Keystore operation on every phone or successful app restore to a replacement device.

## Important production blockers

- The SQLCipher key in these tests is synthetic. The production app must generate a new cryptographically random key and must never hard-code or log it.
- The key test checks storage across independent plugin objects in one app installation. It does not test process-death, OS restore, device migration, Keystore invalidation, or recovery after key loss on a real phone.
- Android Auto Backup can copy app data and shared preferences, but Android Keystore key material is device-bound. The secure-storage package warns that restoring its encrypted preferences without the original Keystore key can cause an unwrap failure. Backup exclusions or a reviewed backup policy are required before release.
- The current repository does not contain a checked-in Android manifest/backup-rule set for the mobile app; CI generates the Android wrapper. The release build must explicitly define and test backup and device-transfer behaviour.
- The file-promotion state machine does not fsync the containing directory or test abrupt power loss, filesystem corruption, low-storage failures, or OEM-specific rename behaviour. It is not evidence of power-loss durability.
- The production local database remains ordinary SQLite. No production SQLCipher dependency, key, migration, file replacement, or startup switch is included here.
- Do not use real student, guardian, staff, attendance, result, or fee information in this POC. Do not merge it as a production encryption implementation.

## Compatibility gate

The POC pins `sqflite_sqlcipher 3.3.0`, `flutter_secure_storage 10.3.4`, and `flutter_lints 5.0.0` as experiments against the app's Dart 3.6 SDK floor. This is not a general device compatibility guarantee. The exact Flutter, Dart, Android SDK, Gradle, and supported-phone versions still require validation before any production decision.
