import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as plain;
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;
import 'package:lion_of_judah_school_connect/data/local_database.dart';
import 'package:sqlcipher_schema_poc/crash_safe_file_promotion.dart';

/// End-to-end POC only: exports the real v16 app schema, then exercises the
/// journaled file-promotion recovery against that encrypted database.
/// Every inserted value and key is synthetic and disposable.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'recovers interrupted promotion of a verified encrypted v16 school database',
    (tester) async {
      const databaseKeyName = 'sqlcipher_poc.current_schema_key.v1';
      const journalKeyName = 'sqlcipher_poc.current_schema_journal.v1';
      const studentId = 'student-promotion-synthetic-1';
      const operationId = 'operation-promotion-synthetic-1';

      final directory = await plain.getDatabasesPath();
      final livePath = p.join(directory, 'lion_school_connect.recovery.poc.db');
      final stagedPath = p.join(directory, 'lion_school_connect.recovery.poc.tmp');
      final backupPath = p.join(directory, 'lion_school_connect.plaintext.poc.bak');
      final storage = FlutterSecureStorage(
        aOptions: AndroidOptions(resetOnError: false),
      );

      final testDatabase = LocalDatabase.forTestingAtPath(livePath);
      await storage.delete(key: databaseKeyName);
      await storage.delete(key: journalKeyName);
      await plain.deleteDatabase(livePath);
      for (final path in [stagedPath, backupPath]) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }

      try {
        final source = await testDatabase.database;
        await source.transaction((txn) async {
          await txn.insert('cached_students', {
            'id': studentId,
            'school_id': 'school-promotion-synthetic-1',
            'admission_number': 'PROMO-SYN-001',
            'display_name': 'Synthetic learner for promotion test',
            'class_id': 'class-promotion-synthetic-1',
            'updated_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('sync_outbox', {
            'operation_id': operationId,
            'school_id': 'school-promotion-synthetic-1',
            'actor_user_id': 'staff-promotion-synthetic-1',
            'entity_type': 'attendance',
            'entity_id': 'attendance-promotion-synthetic-1',
            'operation_type': 'create',
            'payload_json': '{"kind":"attendance","status":"present"}',
            'schema_version': LocalDatabase.schemaVersion,
            'created_at_device': '2026-12-03T10:01:00.000Z',
            'sync_state': 'pending',
          });
          await txn.insert('app_metadata', {
            'key': 'sqlcipher_promotion_test',
            'value': 'synthetic-v16',
          });
        });

        final sourceStudent = await source.query(
          'cached_students',
          where: 'id = ?',
          whereArgs: [studentId],
        );
        final sourceOutbox = await source.query(
          'sync_outbox',
          where: 'operation_id = ?',
          whereArgs: [operationId],
        );
        expect(sourceStudent, hasLength(1));
        expect(sourceOutbox, hasLength(1));
        expect(sourceOutbox.single['sync_state'], 'pending');

        final random = Random.secure();
        final keyBytes = List<int>.generate(32, (_) => random.nextInt(256));
        final databaseKey = base64Encode(keyBytes);
        await storage.write(key: databaseKeyName, value: databaseKey);
        expect(await storage.read(key: databaseKeyName), databaseKey);

        // Checkpoint and close the real source before exporting. This is a
        // required precondition, not a test of concurrent/WAL-live migration.
        final checkpoint = await source.rawQuery('PRAGMA wal_checkpoint(FULL)');
        expect(checkpoint, isNotEmpty);
        expect((checkpoint.single['busy'] as num).toInt(), 0);
        await testDatabase.close();

        final exporter = await cipher.openDatabase(livePath);
        try {
          await exporter.execute(
            'ATTACH DATABASE ${_sqlString(stagedPath)} '
            'AS encrypted KEY ${_sqlString(databaseKey)}',
          );
          try {
            await exporter.rawQuery("SELECT sqlcipher_export('encrypted')");
            await exporter.execute(
              'PRAGMA encrypted.user_version = ${LocalDatabase.schemaVersion}',
            );
          } finally {
            await exporter.execute('DETACH DATABASE encrypted');
          }
        } finally {
          await exporter.close();
        }

        Future<bool> verifyEncryptedFile(String path) async {
          final key = await storage.read(key: databaseKeyName);
          if (key == null || key != databaseKey) return false;
          plain.Database? candidate;
          try {
            candidate = await cipher.openDatabase(path, password: key);
            final integrity = await candidate.rawQuery('PRAGMA integrity_check');
            final version = await candidate.rawQuery('PRAGMA user_version');
            final students = await candidate.query(
              'cached_students',
              where: 'id = ?',
              whereArgs: [studentId],
            );
            final outbox = await candidate.query(
              'sync_outbox',
              where: 'operation_id = ?',
              whereArgs: [operationId],
            );
            return integrity.single.values.single == 'ok' &&
                (version.single.values.single as num).toInt() ==
                    LocalDatabase.schemaVersion &&
                students.length == 1 &&
                students.single['display_name'] ==
                    sourceStudent.single['display_name'] &&
                outbox.length == 1 &&
                outbox.single['sync_state'] == 'pending' &&
                outbox.single['payload_json'] ==
                    sourceOutbox.single['payload_json'];
          } on Object {
            return false;
          } finally {
            await candidate?.close();
          }
        }

        expect(await verifyEncryptedFile(stagedPath), isTrue);

        final firstProcess = CrashSafeFilePromotion(
          journalStore: FlutterSecureMigrationJournalStore(
            storage: storage,
            key: journalKeyName,
          ),
          verifyEncryptedFile: verifyEncryptedFile,
          onCheckpoint: (checkpoint) async {
            if (checkpoint == PromotionCheckpoint.encryptedFilePromoted) {
              throw const SimulatedProcessStop();
            }
          },
        );

        await expectLater(
          firstProcess.promote(
            liveDatabasePath: livePath,
            stagedEncryptedPath: stagedPath,
            plaintextBackupPath: backupPath,
          ),
          throwsA(isA<SimulatedProcessStop>()),
        );
        expect(await File(livePath).exists(), isTrue);
        expect(await File(backupPath).exists(), isTrue);
        expect(await File(stagedPath).exists(), isFalse);
        expect(await storage.read(key: journalKeyName), contains('promoting'));

        // A fresh coordinator represents the next app process. It must
        // verify the actual encrypted database before completing the journal.
        final restartedProcess = CrashSafeFilePromotion(
          journalStore: FlutterSecureMigrationJournalStore(
            storage: storage,
            key: journalKeyName,
          ),
          verifyEncryptedFile: verifyEncryptedFile,
        );
        expect(await restartedProcess.recover(), isTrue);
        expect(await storage.read(key: journalKeyName), contains('complete'));
        expect(await verifyEncryptedFile(livePath), isTrue);
        expect(await File(backupPath).exists(), isTrue);

        final encrypted = await cipher.openDatabase(
          livePath,
          password: databaseKey,
        );
        try {
          expect(
            await encrypted.query(
              'cached_students',
              where: 'id = ?',
              whereArgs: [studentId],
            ),
            equals(sourceStudent),
          );
          expect(
            await encrypted.query(
              'sync_outbox',
              where: 'operation_id = ?',
              whereArgs: [operationId],
            ),
            equals(sourceOutbox),
          );
        } finally {
          await encrypted.close();
        }

        // The retained source backup must still be ordinary SQLite and must
        // contain the same unsent work until a separate cleanup policy exists.
        final plaintextBackup = await plain.openDatabase(
          backupPath,
          readOnly: true,
        );
        try {
          expect(
            await plaintextBackup.query(
              'cached_students',
              where: 'id = ?',
              whereArgs: [studentId],
            ),
            equals(sourceStudent),
          );
          expect(
            await plaintextBackup.query(
              'sync_outbox',
              where: 'operation_id = ?',
              whereArgs: [operationId],
            ),
            equals(sourceOutbox),
          );
        } finally {
          await plaintextBackup.close();
        }

        await expectLater(
          () async {
            final plainReader = await plain.openDatabase(
              livePath,
              readOnly: true,
            );
            try {
              await plainReader.query('cached_students');
            } finally {
              await plainReader.close();
            }
          },
          throwsA(anything),
        );
      } finally {
        await testDatabase.close();
        await storage.delete(key: databaseKeyName);
        await storage.delete(key: journalKeyName);
        await plain.deleteDatabase(livePath);
        for (final path in [stagedPath, backupPath]) {
          final file = File(path);
          if (await file.exists()) await file.delete();
        }
      }
    },
  );
}

String _sqlString(String value) => "'${value.replaceAll("'", "''")}'";

class SimulatedProcessStop implements Exception {
  const SimulatedProcessStop();
}
