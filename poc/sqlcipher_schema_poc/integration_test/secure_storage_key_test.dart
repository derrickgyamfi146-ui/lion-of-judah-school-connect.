import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Android secure storage for an SQLCipher key', () {
    const keyName = 'sqlcipher_poc.synthetic_database_key.v1';

    testWidgets(
      'stores a random 256-bit key and reads it from a new storage instance',
      (tester) async {
        // Avoid reset-on-error for this test: a storage/Keystore problem must
        // surface as a failure, not silently clear the stored test value.
        final storage = FlutterSecureStorage(
          aOptions: AndroidOptions(resetOnError: false),
        );
        await storage.delete(key: keyName);

        try {
          final random = Random.secure();
          final keyBytes = List<int>.generate(
            32,
            (_) => random.nextInt(256),
          );
          final encodedKey = base64Encode(keyBytes);

          await storage.write(key: keyName, value: encodedKey);

          expect(await storage.read(key: keyName), encodedKey);

          // A fresh plugin object must be able to retrieve the same value
          // within this app installation.
          final reopenedStorage = FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: false),
          );
          final reopenedValue = await reopenedStorage.read(key: keyName);
          expect(reopenedValue, isNotNull);

          final reopenedBytes = base64Decode(reopenedValue!);
          expect(reopenedBytes, hasLength(32));
          expect(reopenedBytes, keyBytes);

          await reopenedStorage.delete(key: keyName);
          expect(await storage.read(key: keyName), isNull);
        } finally {
          await storage.delete(key: keyName);
        }
      },
    );

    testWidgets('does not invent a missing database key', (tester) async {
      final storage = FlutterSecureStorage(
        aOptions: AndroidOptions(resetOnError: false),
      );
      await storage.delete(key: keyName);

      expect(await storage.read(key: keyName), isNull);
    });
  });
}
