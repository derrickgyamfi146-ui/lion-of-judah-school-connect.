import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as plain;
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;

/// Exercises SQLCipher's supported export path against a realistic synthetic
/// school database. This is still a lab test, not the production migrator.
void main() {
  group('SQLCipher full-database export migration', () {
    late String directory;
    late String sourcePath;
    late String encryptedPath;

    // Synthetic-only value. Production must generate and store a random key.
    const testKey = 'poc-only-export-key-4d7a9e';

    setUp(() async {
      directory = await plain.getDatabasesPath();
      sourcePath = p.join(directory, 'sqlcipher_export_source.db');
      encryptedPath = p.join(directory, 'sqlcipher_export_target.db');
      await plain.deleteDatabase(sourcePath);
      await plain.deleteDatabase(encryptedPath);
    });

    tearDown(() async {
      await plain.deleteDatabase(sourcePath);
      await plain.deleteDatabase(encryptedPath);
    });

    testWidgets(
      'exports schema, indexes, triggers, views, foreign keys and queued work',
      (tester) async {
        final source = await plain.openDatabase(
          sourcePath,
          version: 16,
          onConfigure: (db) async {
            await db.execute('PRAGMA foreign_keys = ON');
          },
          onCreate: (db, version) async {
            await db.execute('PRAGMA application_id = 1279933267');
            await db.execute('''
              CREATE TABLE students (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                admission_number TEXT NOT NULL UNIQUE,
                display_name TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE sync_outbox (
                operation_id TEXT PRIMARY KEY,
                student_id INTEGER NOT NULL,
                payload_json TEXT NOT NULL,
                sync_state TEXT NOT NULL
                  CHECK(sync_state IN ('pending', 'synced', 'failed', 'conflict')),
                created_at TEXT NOT NULL,
                FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE RESTRICT
              )
            ''');
            await db.execute('''
              CREATE TABLE sync_audit (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                operation_id TEXT NOT NULL,
                new_state TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE INDEX idx_sync_outbox_state_created
              ON sync_outbox(sync_state, created_at)
            ''');
            await db.execute('''
              CREATE TRIGGER trg_sync_outbox_state_audit
              AFTER UPDATE OF sync_state ON sync_outbox
              BEGIN
                INSERT INTO sync_audit(operation_id, new_state)
                VALUES (NEW.operation_id, NEW.sync_state);
              END
            ''');
            await db.execute('''
              CREATE VIEW pending_sync_outbox AS
              SELECT operation_id, student_id, payload_json, created_at
              FROM sync_outbox
              WHERE sync_state IN ('pending', 'failed', 'conflict')
            ''');
            await db.insert('students', {
              'id': 41,
              'admission_number': 'SYN-0041',
              'display_name': 'Synthetic learner one',
            });
            await db.insert('students', {
              'id': 87,
              'admission_number': 'SYN-0087',
              'display_name': 'Synthetic learner two',
            });
            await db.insert('sync_outbox', {
              'operation_id': 'op-pending-001',
              'student_id': 41,
              'payload_json': '{"kind":"attendance","status":"present"}',
              'sync_state': 'pending',
              'created_at': '2026-12-03T08:00:00.000Z',
            });
            await db.insert('sync_outbox', {
              'operation_id': 'op-failed-002',
              'student_id': 87,
              'payload_json': '{"kind":"result","score":17}',
              'sync_state': 'failed',
              'created_at': '2026-12-03T08:05:00.000Z',
            });
          },
        );
        await source.close();

        // SQLCipher's sqlcipher_export copies a complete schema/data set. The
        // source connection intentionally has no password because the legacy
        // file is ordinary SQLite. Escape values as SQL string literals.
        final exporter = await cipher.openDatabase(sourcePath);
        try {
          final sourceUserVersion =
              (await exporter.rawQuery('PRAGMA user_version')).single.values.single as int;
          final sourceApplicationId =
              (await exporter.rawQuery('PRAGMA application_id')).single.values.single as int;
          await exporter.execute(
            "ATTACH DATABASE ${_sqlString(encryptedPath)} "
            "AS encrypted KEY ${_sqlString(testKey)}",
          );
          try {
            await exporter.rawQuery("SELECT sqlcipher_export('encrypted')");
            // sqlcipher_export copies schema and rows, not SQLite file-header
            // metadata. Restore both values on the attached target explicitly.
            await exporter.execute(
              'PRAGMA encrypted.user_version = $sourceUserVersion',
            );
            await exporter.execute(
              'PRAGMA encrypted.application_id = $sourceApplicationId',
            );
          } finally {
            await exporter.execute('DETACH DATABASE encrypted');
          }
        } finally {
          await exporter.close();
        }

        final target = await cipher.openDatabase(
          encryptedPath,
          password: testKey,
        );
        try {
          expect(
            (await target.rawQuery('PRAGMA user_version')).single.values.single,
            16,
          );
          expect(
            (await target.rawQuery('PRAGMA application_id')).single.values.single,
            1279933267,
          );
          final schema = await _schemaObjects(target);
          expect(
            schema.map((row) => '${row['type']}:${row['name']}').toList(),
            containsAll([
              'table:students',
              'table:sync_outbox',
              'table:sync_audit',
              'index:idx_sync_outbox_state_created',
              'trigger:trg_sync_outbox_state_audit',
              'view:pending_sync_outbox',
            ]),
          );

          expect(
            await target.query('students', orderBy: 'id'),
            equals([
              {
                'id': 41,
                'admission_number': 'SYN-0041',
                'display_name': 'Synthetic learner one',
              },
              {
                'id': 87,
                'admission_number': 'SYN-0087',
                'display_name': 'Synthetic learner two',
              },
            ]),
          );
          expect(
            await target.query('sync_outbox', orderBy: 'operation_id'),
            hasLength(2),
          );
          expect(
            await target.query('pending_sync_outbox', orderBy: 'operation_id'),
            hasLength(2),
          );
          expect(await target.rawQuery('PRAGMA foreign_key_check'), isEmpty);
          expect(
            (await target.rawQuery('PRAGMA integrity_check')).single.values.single,
            'ok',
          );

          // Prove the copied trigger and AUTOINCREMENT sequence remain usable.
          await target.update(
            'sync_outbox',
            {'sync_state': 'synced'},
            where: 'operation_id = ?',
            whereArgs: ['op-pending-001'],
          );
          expect(await target.query('sync_audit'), hasLength(1));
          final newStudentId = await target.insert('students', {
            'admission_number': 'SYN-0099',
            'display_name': 'Synthetic learner three',
          });
          expect(newStudentId, greaterThan(87));

          // The legacy source must remain readable and unchanged after export.
          final original = await plain.openDatabase(
            sourcePath,
            readOnly: true,
          );
          try {
            expect(
              await original.query('sync_outbox', orderBy: 'operation_id'),
              hasLength(2),
            );
            expect(await original.query('sync_audit'), isEmpty);
          } finally {
            await original.close();
          }

          // Ordinary SQLite must not be able to read the encrypted copy.
          final ordinaryReader = await plain.openDatabase(
            encryptedPath,
            readOnly: true,
          );
          try {
            await expectLater(
              ordinaryReader.rawQuery('SELECT * FROM students'),
              throwsA(anything),
            );
          } finally {
            await ordinaryReader.close();
          }
        } finally {
          await target.close();
        }
      },
    );
  });
}

String _sqlString(String value) => "'${value.replaceAll("'", "''")}'";

Future<List<Map<String, Object?>>> _schemaObjects(plain.Database db) async {
  return db.rawQuery('''
    SELECT type, name
    FROM sqlite_master
    WHERE name NOT LIKE 'sqlite_%'
    ORDER BY type, name
  ''');
}
