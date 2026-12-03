import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as plain;
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;
import 'package:lion_of_judah_school_connect/data/local_database.dart';

/// This test opens the real production LocalDatabase schema from the path
/// dependency, but uses synthetic rows and temporary database files only.
/// It deliberately does not change the production app startup or DB driver.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('SQLCipher export of the current school app schema', () {
    const testKey = 'synthetic-only-sqlcipher-schema-poc-key';
    late String databaseDirectory;
    late String sourcePath;
    late String encryptedPath;
    late LocalDatabase testDatabase;

    const expectedTables = <String>[
      'android_metadata',
      'app_metadata',
      'attendance_drafts',
      'cached_classes',
      'cached_communications',
      'cached_fee_invoices',
      'cached_guardian_data',
      'cached_result_entry_options',
      'cached_students',
      'encrypted_student_registration_drafts',
      'fee_payment_drafts',
      'preview_calendar_events',
      'preview_communication_items',
      'preview_homework_assignments',
      'preview_timetable_lessons',
      'student_result_drafts',
      'sync_outbox',
    ];

    setUp(() async {
      databaseDirectory = await plain.getDatabasesPath();
      sourcePath = p.join(databaseDirectory, 'lion_school_connect.sqlcipher-source.poc.db');
      encryptedPath = p.join(databaseDirectory, 'lion_school_connect.sqlcipher.poc.db');
      await plain.deleteDatabase(sourcePath);
      await plain.deleteDatabase(encryptedPath);
      testDatabase = LocalDatabase.forTestingAtPath(sourcePath);
    });

    tearDown(() async {
      await testDatabase.close();
      await plain.deleteDatabase(sourcePath);
      await plain.deleteDatabase(encryptedPath);
    });

    testWidgets(
      'rejects the production database path in the test-only constructor',
      (tester) async {
        final productionPath = p.join(
          await plain.getDatabasesPath(),
          'lion_school_connect.db',
        );
        final unsafeTestDatabase =
            LocalDatabase.forTestingAtPath(productionPath);
        await expectLater(
          unsafeTestDatabase.database,
          throwsA(isA<StateError>()),
        );
        await unsafeTestDatabase.close();
      },
    );

    testWidgets(
      'preserves every current v16 table, index, row and pending operation',
      (tester) async {
        expect(LocalDatabase.schemaVersion, 16);
        final source = await testDatabase.database;

        await source.transaction((txn) async {
          await txn.insert('cached_students', {
            'id': 'student-synthetic-1',
            'school_id': 'school-synthetic-1',
            'admission_number': 'SYN-0001',
            'display_name': 'Synthetic learner one',
            'class_id': 'class-synthetic-1',
            'updated_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('cached_classes', {
            'id': 'class-synthetic-1',
            'school_id': 'school-synthetic-1',
            'name': 'Synthetic JHS 1',
            'level': 'JHS',
            'stream_name': 'A',
            'updated_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('attendance_drafts', {
            'id': 'attendance-synthetic-1',
            'school_id': 'school-synthetic-1',
            'student_id': 'student-synthetic-1',
            'class_id': 'class-synthetic-1',
            'attendance_date': '2026-12-03',
            'status': 'present',
            'operation_id': 'operation-attendance-synthetic-1',
            'created_at': '2026-12-03T10:00:00.000Z',
            'updated_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('sync_outbox', {
            'operation_id': 'operation-attendance-synthetic-1',
            'school_id': 'school-synthetic-1',
            'actor_user_id': 'staff-synthetic-1',
            'entity_type': 'attendance',
            'entity_id': 'attendance-synthetic-1',
            'operation_type': 'create',
            'payload_json': '{"status":"present","kind":"attendance"}',
            'schema_version': 16,
            'created_at_device': '2026-12-03T10:00:00.000Z',
            'sync_state': 'pending',
          });
          await txn.insert('app_metadata', {
            'key': 'poc_marker',
            'value': 'schema-v16-preserved',
          });
          await txn.insert('cached_fee_invoices', {
            'id': 'invoice-synthetic-1',
            'school_id': 'school-synthetic-1',
            'student_id': 'student-synthetic-1',
            'invoice_number': 'SYN-INV-001',
            'description': 'Synthetic school fee',
            'amount_due_pesewas': 100000,
            'amount_paid_pesewas': 0,
            'balance_pesewas': 100000,
            'currency': 'GHS',
            'status': 'issued',
            'updated_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('fee_payment_drafts', {
            'id': 'fee-payment-synthetic-1',
            'school_id': 'school-synthetic-1',
            'invoice_id': 'invoice-synthetic-1',
            'amount_paid_pesewas': 1000,
            'payment_method': 'cash',
            'reference_note': 'synthetic-only',
            'operation_id': 'operation-fee-synthetic-1',
            'received_at_device': '2026-12-03T10:01:00.000Z',
            'created_at': '2026-12-03T10:01:00.000Z',
            'updated_at': '2026-12-03T10:01:00.000Z',
          });
          await txn.insert('cached_communications', {
            'user_id': 'guardian-synthetic-1',
            'school_id': 'school-synthetic-1',
            'resource': 'announcements',
            'payload_json': '[{"title":"Synthetic notice"}]',
            'fetched_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('cached_guardian_data', {
            'user_id': 'guardian-synthetic-1',
            'school_id': 'school-synthetic-1',
            'resource': 'children',
            'payload_json': '[{"id":"student-synthetic-1"}]',
            'fetched_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('student_result_drafts', {
            'id': 'result-synthetic-1',
            'school_id': 'school-synthetic-1',
            'actor_user_id': 'teacher-synthetic-1',
            'student_id': 'student-synthetic-1',
            'class_id': 'class-synthetic-1',
            'subject_id': 'subject-synthetic-1',
            'term_id': 'term-synthetic-1',
            'assessment_name': 'Synthetic test',
            'score': 17,
            'maximum_score': 20,
            'teacher_comment': 'Synthetic comment',
            'result_status': 'draft',
            'operation_id': 'operation-result-synthetic-1',
            'created_at': '2026-12-03T10:02:00.000Z',
            'updated_at': '2026-12-03T10:02:00.000Z',
          });
          await txn.insert('cached_result_entry_options', {
            'user_id': 'teacher-synthetic-1',
            'school_id': 'school-synthetic-1',
            'class_key': 'class-synthetic-1',
            'payload_json': '{"subjects":["Synthetic subject"]}',
            'fetched_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('preview_timetable_lessons', {
            'id': 'preview-lesson-synthetic-1',
            'subject': 'Synthetic subject',
            'school_class': 'Synthetic JHS 1',
            'teacher': 'Synthetic teacher',
            'day': 'Monday',
            'start_time': '08:00',
            'end_time': '08:40',
            'created_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('preview_homework_assignments', {
            'id': 'preview-homework-synthetic-1',
            'title': 'Synthetic homework',
            'subject': 'Synthetic subject',
            'school_class': 'Synthetic JHS 1',
            'due_date': '2026-12-05',
            'instructions': 'Synthetic instructions',
            'created_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('preview_calendar_events', {
            'id': 'preview-event-synthetic-1',
            'title': 'Synthetic event',
            'event_date': '2026-12-10',
            'details': 'Synthetic details',
            'created_at': '2026-12-03T10:00:00.000Z',
          });
          await txn.insert('encrypted_student_registration_drafts', {
            'id': 'encrypted-draft-synthetic-1',
            'school_id': 'school-synthetic-1',
            'actor_user_id': 'staff-synthetic-1',
            'operation_id': 'operation-admission-synthetic-1',
            'encrypted_payload': 'synthetic-ciphertext-only',
            'nonce': 'synthetic-nonce',
            'mac': 'synthetic-mac',
            'created_at': '2026-12-03T10:03:00.000Z',
            'sync_state': 'needs_review',
          });
          await txn.insert('preview_communication_items', {
            'id': 'preview-message-synthetic-1',
            'title': 'Synthetic announcement',
            'body': 'Synthetic body',
            'language': 'English',
            'item_type': 'notice',
            'created_at': '2026-12-03T10:00:00.000Z',
          });
        });

        final sourceTables = await _tableNames(source);
        expect(sourceTables.toSet(), expectedTables.toSet());
        final sourceCounts = await _rowCounts(source, expectedTables);
        final sourceIndexes = await _indexNames(source);
        final sourceSchemaObjects = await _schemaObjects(source);
        final sourceRows = await _tableRows(source, expectedTables);
        final userVersion = (await source.rawQuery('PRAGMA user_version'))
            .single.values.single as int;
        await source.rawQuery('PRAGMA wal_checkpoint(FULL)');
        await testDatabase.close();

        // Attach a new encrypted target and export the real production schema.
        final exporter = await cipher.openDatabase(sourcePath);
        try {
          await exporter.execute(
            'ATTACH DATABASE ${_sqlString(encryptedPath)} '
            'AS encrypted KEY ${_sqlString(testKey)}',
          );
          try {
            await exporter.rawQuery("SELECT sqlcipher_export('encrypted')");
            await exporter.execute('PRAGMA encrypted.user_version = $userVersion');
          } finally {
            await exporter.execute('DETACH DATABASE encrypted');
          }
        } finally {
          await exporter.close();
        }

        final encrypted = await cipher.openDatabase(
          encryptedPath,
          password: testKey,
        );
        try {
          expect(await _tableNames(encrypted), sourceTables);
          expect(await _rowCounts(encrypted, expectedTables), sourceCounts);
          expect(await _indexNames(encrypted), sourceIndexes);
          expect(await _schemaObjects(encrypted), equals(sourceSchemaObjects));
          expect(await _tableRows(encrypted, expectedTables), equals(sourceRows));
          expect(
            (await encrypted.rawQuery('PRAGMA user_version')).single.values.single,
            userVersion,
          );
          expect(await encrypted.rawQuery('PRAGMA foreign_key_check'), isEmpty);
          expect(
            (await encrypted.rawQuery('PRAGMA integrity_check')).single.values.single,
            'ok',
          );
          expect(
            (await encrypted.query(
              'sync_outbox',
              columns: ['operation_id', 'sync_state', 'payload_json'],
            )).single,
            containsPair('sync_state', 'pending'),
          );
          expect(
            (await encrypted.query(
              'fee_payment_drafts',
              columns: ['operation_id', 'sync_state'],
            )).single['sync_state'],
            'pending',
          );
          expect(
            (await encrypted.query(
              'encrypted_student_registration_drafts',
              columns: ['encrypted_payload', 'nonce', 'mac'],
            )).single['encrypted_payload'],
            'synthetic-ciphertext-only',
          );

          // The original plaintext source remains intact after export.
          final original = await plain.openDatabase(sourcePath, readOnly: true);
          try {
            expect(await _tableNames(original), sourceTables);
            expect(await _rowCounts(original, expectedTables), sourceCounts);
            expect(await _tableRows(original, expectedTables), equals(sourceRows));
            expect(
              await _schemaObjects(original),
              equals(sourceSchemaObjects),
            );
          } finally {
            await original.close();
          }
        } finally {
          await encrypted.close();
        }

        // The exported file must not be readable as ordinary SQLite.
        await expectLater(
          () async {
            final ordinaryReader = await plain.openDatabase(
              encryptedPath,
              readOnly: true,
            );
            try {
              await ordinaryReader.rawQuery('SELECT * FROM cached_students');
            } finally {
              await ordinaryReader.close();
            }
          },
          throwsA(anything),
        );

        // A wrong key must not open the encrypted copy.
        await expectLater(
          () async {
            final wrongKeyReader = await cipher.openDatabase(
              encryptedPath,
              password: 'wrong-synthetic-key',
            );
            try {
              await wrongKeyReader.rawQuery('SELECT * FROM cached_students');
            } finally {
              await wrongKeyReader.close();
            }
          },
          throwsA(anything),
        );
      },
    );
  });
}

Future<List<String>> _tableNames(plain.Database db) async {
  final rows = await db.rawQuery('''
    SELECT name
    FROM sqlite_master
    WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
    ORDER BY name
  ''');
  return rows.map((row) => row['name']! as String).toList(growable: false);
}

Future<Map<String, int>> _rowCounts(
  plain.Database db,
  List<String> tables,
) async {
  final counts = <String, int>{};
  for (final table in tables) {
    final result = await db.rawQuery('SELECT COUNT(*) AS n FROM "$table"');
    counts[table] = (result.single['n']! as num).toInt();
  }
  return counts;
}

Future<List<String>> _indexNames(plain.Database db) async {
  final rows = await db.rawQuery('''
    SELECT name
    FROM sqlite_master
    WHERE type = 'index' AND name NOT LIKE 'sqlite_%'
    ORDER BY name
  ''');
  return rows.map((row) => row['name']! as String).toList(growable: false);
}

Future<List<Map<String, Object?>>> _schemaObjects(plain.Database db) async {
  final rows = await db.rawQuery('''
    SELECT type, name, tbl_name, sql
    FROM sqlite_master
    WHERE name NOT LIKE 'sqlite_%'
      AND sql IS NOT NULL
      AND type IN ('table', 'index', 'trigger', 'view')
    ORDER BY type, name
  ''');
  return rows
      .map(
        (row) => <String, Object?>{
          'type': row['type'],
          'name': row['name'],
          'tbl_name': row['tbl_name'],
          'sql': row['sql'],
        },
      )
      .toList(growable: false);
}

Future<Map<String, List<Map<String, Object?>>>> _tableRows(
  plain.Database db,
  List<String> tables,
) async {
  final contents = <String, List<Map<String, Object?>>>{};
  for (final table in tables) {
    final rows = await db.query(table);
    final normalized = rows.map((row) {
      final columns = row.keys.toList()..sort();
      return <String, Object?>{
        for (final column in columns)
          column: _normalizeSqlValue(row[column]),
      };
    }).toList();
    normalized.sort(
      (left, right) => jsonEncode(left).compareTo(jsonEncode(right)),
    );
    contents[table] = normalized;
  }
  return contents;
}

Object? _normalizeSqlValue(Object? value) {
  // sqflite exposes SQLite BLOB values as integer byte lists. Convert them to
  // ordinary lists so JSON ordering and deep equality are deterministic.
  if (value is List<int>) {
    return value.toList(growable: false);
  }
  return value;
}

String _sqlString(String value) => "'${value.replaceAll("'", "''")}'";
