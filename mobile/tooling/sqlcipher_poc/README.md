# Isolated Android SQLCipher proof of concept

**Not production code. Do not import this package into the school app.**

This separate Flutter package is intended to test the Android SQLCipher plugin without changing the production app's dependency graph, database, signing identity, or update path.

## Scope

The integration tests use synthetic records only and check:

- encrypted database close/reopen persistence;
- rejection of a wrong key;
- rejection by ordinary SQLite of an encrypted database;
- rejection by SQLCipher of an ordinary plaintext database;
- a small synthetic copy exercise with row, integrity, and foreign-key checks.

The copy exercise is deliberately not a migration implementation. It does not copy arbitrary schemas, indexes, triggers, WAL state, or production outbox data.

## Run on an Android device or emulator

From this directory:

```sh
flutter pub get
flutter test integration_test/sqlcipher_smoke_test.dart
```

If using an attached Android device:

```sh
flutter test integration_test/sqlcipher_smoke_test.dart -d <device-id>
```

The test key is a fixed synthetic value and is unsafe for real records. Production key generation, Android Keystore-backed storage, backup/restore, key-loss recovery, crash-safe migration, and release ProGuard configuration are all outside this proof of concept.

## Compatibility gate

The POC pins `sqflite_sqlcipher 3.3.0` as an experiment because the production app currently declares Dart 3.6. This is not a compatibility guarantee. The package must compile and pass on the exact Android SDK, Gradle, Flutter, and Dart toolchain used by CI and supported phones before any production decision.
