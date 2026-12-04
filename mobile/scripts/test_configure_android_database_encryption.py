import unittest

from verify_local_database_encryption import (
    DatabaseEncryptionConfigurationError,
    verify_local_database_encryption,
)


VALID_DATABASE_SOURCE = """
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class LocalDatabase {
  Future<Database> open(String path) async {
    final secureStorage = const FlutterSecureStorage();
    final databaseKey = await secureStorage.read(key: 'school-db-key-v1');
    if (databaseKey == null || databaseKey.isEmpty) {
      throw StateError('Database key unavailable');
    }
    return openDatabase(
      path,
      password: databaseKey,
      version: 1,
    );
  }
}
"""

VALID_PUBSPEC = """
dependencies:
  sqflite_sqlcipher: ^1.0.0
  flutter_secure_storage: ^10.0.0
"""


class VerifyLocalDatabaseEncryptionTests(unittest.TestCase):
    def test_accepts_sqlcipher_driver_with_secure_key_wiring(self):
        verify_local_database_encryption(
            VALID_DATABASE_SOURCE,
            VALID_PUBSPEC,
        )

    def test_rejects_the_current_plaintext_sqflite_driver(self):
        source = VALID_DATABASE_SOURCE.replace(
            "package:sqflite_sqlcipher/sqflite.dart",
            "package:sqflite/sqflite.dart",
        )
        with self.assertRaisesRegex(
            DatabaseEncryptionConfigurationError,
            "plaintext sqflite",
        ):
            verify_local_database_encryption(source, VALID_PUBSPEC)

    def test_rejects_missing_sqlcipher_dependency(self):
        with self.assertRaisesRegex(
            DatabaseEncryptionConfigurationError,
            "does not declare a SQLCipher",
        ):
            verify_local_database_encryption(
                VALID_DATABASE_SOURCE,
                "dependencies:\n  sqflite: ^2.4.2\n",
            )

    def test_rejects_database_open_without_an_encryption_key(self):
        source = VALID_DATABASE_SOURCE.replace(
            "      password: databaseKey,\n",
            "",
        )
        source = source.replace(
            "      password: databaseKey,",
            "      version: 1,",
        )
        with self.assertRaisesRegex(
            DatabaseEncryptionConfigurationError,
            "does not pass an encryption key",
        ):
            verify_local_database_encryption(source, VALID_PUBSPEC)

    def test_rejects_a_key_not_read_from_secure_storage(self):
        source = VALID_DATABASE_SOURCE.replace(
            "final secureStorage = const FlutterSecureStorage();",
            "final secureStorage = Object();",
        )
        with self.assertRaisesRegex(
            DatabaseEncryptionConfigurationError,
            "not visibly read from secure storage",
        ):
            verify_local_database_encryption(source, VALID_PUBSPEC)


if __name__ == "__main__":
    unittest.main()
