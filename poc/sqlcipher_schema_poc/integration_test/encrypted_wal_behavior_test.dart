import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as plain;
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;

/// Synthetic-only SQLCipher WAL test. It confirms that committed rows written
/// while WAL mode is active are visible to another connection, that the WAL
/// sidecar does not expose a known plaintext marker, and that data survives a
/// normal close/reopen cycle. This is not a power-loss or production-migration
/// test.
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

      plain.Database? writer;
      plain.Database? reader;
      try {
        writer = await cipher.openDatabase(
          databasePath,
          password: key,
          singleInstance: false,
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

        final journalMode = await writer.rawQuery('PRAGMA journal_mode = WAL');
        expect(
          journalMode.single.values.single.toString().toLowerCase(),
          'wal',
        );
        await writer.rawQuery('PRAGMA wal_autocheckpoint = 0');

        await writer.insert('synthetic_wal_records', {
          'marker': marker,
          'detail': List<String>.filled(180, 'synthetic-only-payload').join('|'),
        });

        expect(await walFile.exists(), isTrue);
        final walBytes = await walFile.readAsBytes();
        expect(walBytes.length, greaterThan(32));
        final walText = utf8.decode(walBytes, allowMalformed: true);
        expect(walText.contains(marker), isFalse);

        // A separate connection must see the committed row from the WAL
        // without forcing the first connection to close.
        reader = await cipher.openDatabase(
          databasePath,
          password: key,
          readOnly: true,
          singleInstance: false,
        );
        final visible = await reader.query('synthetic_wal_records');
        expect(visible, hasLength(1));
        expect(visible.single['marker'], marker);

        await reader.close();
        reader = null;
        expect(await walFile.exists(), isTrue);

        await writer.close();
        writer = null;

        // Reopening with the right key must retain the committed record.
        final reopened = await cipher.openDatabase(
          databasePath,
          password: key,
          readOnly: true,
          singleInstance: false,
        );
        try {
          final persisted = await reopened.query('synthetic_wal_records');
          expect(persisted, hasLength(1));
          expect(persisted.single['marker'], marker);
          expect(
            (await reopened.rawQuery('PRAGMA integrity_check'))
                .single.values.single,
            'ok',
          );
        } finally {
          await reopened.close();
        }

        // An ordinary SQLite reader must not be able to query the encrypted
        // main database after all SQLCipher connections have closed.
        await expectLater(
          () async {
            final ordinary = await plain.openDatabase(
              databasePath,
              readOnly: true,
            );
            try {
              await ordinary.query('synthetic_wal_records');
            } finally {
              await ordinary.close();
            }
          },
          throwsA(anything),
        );
      } finally {
        await reader?.close();
        await writer?.close();
        for (final file in [walFile, shmFile, databaseFile]) {
          if (await file.exists()) await file.delete();
        }
      }
    },
  );
}
