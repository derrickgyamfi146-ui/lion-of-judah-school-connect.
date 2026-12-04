import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as plain;
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;

/// Synthetic-only SQLCipher WAL test. It confirms that a committed write
/// creates an encrypted WAL sidecar without exposing a known plaintext marker,
/// and that the committed row survives a normal close/reopen cycle.
///
/// This deliberately does not claim to simulate power loss, a live production
/// migration, concurrent device access, or OEM-specific filesystem behavior.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'keeps committed WAL content encrypted and readable after reopen',
    (tester) async {
      const key = 'synthetic-only-wal-encryption-key';
      const marker = 'SYNTHETIC_WAL_SECRET_MARKER_2026';
      final directory = await plain.getDatabasesPath();
      final databasePath = p.join(
        directory,
        'lion_school_connect.encrypted-wal.poc.db',
      );
      final walPath = '$databasePath-wal';
      final shmPath = '$databasePath-shm';
      final databaseFile = File(databasePath);
      final walFile = File(walPath);
      final shmFile = File(shmPath);

      for (final file in [databaseFile, walFile, shmFile]) {
        if (await file.exists()) await file.delete();
      }

      plain.Database? database;
      try {
        database = await cipher.openDatabase(
          databasePath,
          password: key,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE synthetic_wal_records (
                id INTEGER PRIMARY KEY,
                marker TEXT NOT NULL,
                detail TEXT NOT NULL
              )
            ''');
          },
          version: 1,
        );

        final journalMode = await database.rawQuery('PRAGMA journal_mode = WAL');
        expect(
          journalMode.single.values.single.toString().toLowerCase(),
          'wal',
        );
        await database.rawQuery('PRAGMA wal_autocheckpoint = 0');

        await database.insert('synthetic_wal_records', {
          'marker': marker,
          'detail': List<String>.filled(180, 'synthetic-only-payload').join('|'),
        });

        expect(await walFile.exists(), isTrue);
        final walBytes = await walFile.readAsBytes();
        expect(walBytes.length, greaterThan(32));
        final walText = utf8.decode(walBytes, allowMalformed: true);
        expect(walText.contains(marker), isFalse);

        final committed = await database.query('synthetic_wal_records');
        expect(committed, hasLength(1));
        expect(committed.single['marker'], marker);

        await database.close();
        database = null;

        // Reopening with the same SQLCipher key must retain the WAL commit.
        database = await cipher.openDatabase(
          databasePath,
          password: key,
          readOnly: true,
        );
        final persisted = await database.query('synthetic_wal_records');
        expect(persisted, hasLength(1));
        expect(persisted.single['marker'], marker);
        expect(
          (await database.rawQuery('PRAGMA integrity_check'))
              .single.values.single,
          'ok',
        );
        expect(await database.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      } finally {
        await database?.close();
        for (final file in [walFile, shmFile, databaseFile]) {
          if (await file.exists()) await file.delete();
        }
      }
    },
  );
}
