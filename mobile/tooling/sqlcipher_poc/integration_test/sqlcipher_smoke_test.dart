import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as plain;
import 'package:sqflite_sqlcipher/sqflite.dart' as encrypted;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('SQLCipher Android proof of concept', () {
    late String directory;
    late String encryptedPath;
    late String plaintextPath;

    // Synthetic test key only. Production must generate and securely store a
    // cryptographically random key; never copy this example into the app.
    const testKey = 'poc-only-not-a-production-key-7f3c9b';

    setUp(() async {
      directory = await plain.getDatabasesPath();
      encryptedPath = p.join(directory, 'sqlcipher_poc_encrypted.db');
      plaintextPath = p.join(directory, 'sqlcipher_poc_plaintext.db');
      await plain.deleteDatabase(encryptedPath);
      await plain.deleteDatabase(plaintextPath);
    });

    tearDown(() async {
      await plain.deleteDatabase(encryptedPath);
      await plain.deleteDatabase(plaintextPath);
    });

    testWidgets('encrypted data persists after close and reopen', (tester) async {
      var db = await encrypted.openDatabase(
        encryptedPath,
        password: testKey,
        version: 1,
        onCreate: (database, version) async {
          await database.execute(
            'CREATE TABLE sample (id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
          );
        },
      );
      await db.insert('sample', {'value': 'synthetic-row'});
      await db.close();

      db = await encrypted.openDatabase(encryptedPath, password: testKey);
      final rows = await db.query('sample');
      expect(rows, hasLength(1));
      expect(rows.single['value'], 'synthetic-row');
      final integrity = await db.rawQuery('PRAGMA integrity_check');
      expect(integrity.single.values.single, 'ok');
      await db.close();
    });

    testWidgets('wrong key cannot read encrypted database', (tester) async {
      final db = await encrypted.openDatabase(
        encryptedPath,
        password: testKey,
        version: 1,
        onCreate: (database, version) async {
          await database.execute('CREATE TABLE sample (value TEXT)');
          await database.insert('sample', {'value': 'secret'});
        },
      );
      await db.close();

      await expectLater(
        encrypted.openDatabase(encryptedPath, password: 'definitely-wrong-key'),
        throwsA(anything),
      );
    });

    testWidgets('ordinary SQLite cannot read SQLCipher database', (tester) async {
      final db = await encrypted.openDatabase(
        encryptedPath,
        password: testKey,
        version: 1,
        onCreate: (database, version) async {
          await database.execute('CREATE TABLE sample (value TEXT)');
          await database.insert('sample', {'value': 'secret'});
        },
      );
      await db.close();

      // SQLite may open the file handle without validating encrypted pages.
      // Force a table read: ordinary SQLite must fail to decode SQLCipher pages.
      final ordinaryDb = await plain.openDatabase(encryptedPath, readOnly: true);
      try {
        await expectLater(
          ordinaryDb.rawQuery('SELECT value FROM sample'),
          throwsA(anything),
        );
      } finally {
        await ordinaryDb.close();
      }
    });

    testWidgets('SQLCipher rejects an ordinary plaintext SQLite file', (tester) async {
      final db = await plain.openDatabase(
        plaintextPath,
        version: 1,
        onCreate: (database, version) async {
          await database.execute('CREATE TABLE sample (value TEXT)');
          await database.insert('sample', {'value': 'plaintext'});
        },
      );
      await db.close();

      await expectLater(
        encrypted.openDatabase(plaintextPath, password: testKey),
        throwsA(anything),
      );
    });

    testWidgets('migration-copy exercise preserves rows and foreign keys', (tester) async {
      final source = await plain.openDatabase(
        plaintextPath,
        version: 1,
        onCreate: (database, version) async {
          await database.execute('PRAGMA foreign_keys = ON');
          await database.execute(
            'CREATE TABLE parents (id INTEGER PRIMARY KEY, name TEXT NOT NULL)',
          );
          await database.execute(
            'CREATE TABLE children (id INTEGER PRIMARY KEY, parent_id INTEGER NOT NULL REFERENCES parents(id), note TEXT NOT NULL)',
          );
          await database.insert('parents', {'id': 1, 'name': 'synthetic-parent'});
          await database.insert('children', {'id': 7, 'parent_id': 1, 'note': 'queued-work'});
        },
      );
      final parentRows = await source.query('parents');
      final childRows = await source.query('children');
      await source.close();

      final target = await encrypted.openDatabase(
        encryptedPath,
        password: testKey,
        version: 1,
        onCreate: (database, version) async {
          await database.execute('PRAGMA foreign_keys = ON');
          await database.execute(
            'CREATE TABLE parents (id INTEGER PRIMARY KEY, name TEXT NOT NULL)',
          );
          await database.execute(
            'CREATE TABLE children (id INTEGER PRIMARY KEY, parent_id INTEGER NOT NULL REFERENCES parents(id), note TEXT NOT NULL)',
          );
          await database.insert('parents', parentRows.single);
          await database.insert('children', childRows.single);
        },
      );
      expect(await target.query('parents'), parentRows);
      expect(await target.query('children'), childRows);
      expect(await target.rawQuery('PRAGMA integrity_check'), [
        {'integrity_check': 'ok'},
      ]);
      expect(await target.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await target.close();
    });
  });
}
