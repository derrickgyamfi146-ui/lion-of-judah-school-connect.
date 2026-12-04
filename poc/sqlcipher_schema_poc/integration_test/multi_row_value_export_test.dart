import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as plain;
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;
import 'package:lion_of_judah_school_connect/data/local_database.dart';

/// Expands the isolated SQLCipher schema proof beyond one fixture row per
/// table. This remains a disposable Android-emulator test with synthetic data.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'preserves multiple rows, nulls, empty strings and numeric values',
    (tester) async {
      const encryptionKey = 'synthetic-only-multi-row-sqlcipher-key';
      final directory = await plain.getDatabasesPath();
      final sourcePath = p.join(
        directory,
        'lion_school_connect.multi-row-source.poc.db',
      );
      final encryptedPath = p.join(
        directory,
        'lion_school_connect.multi-row-encrypted.poc.db',
      );
      await plain.deleteDatabase(sourcePath);
      await plain.deleteDatabase(encryptedPath);

      final localDatabase = LocalDatabase.forTestingAtPath(sourcePath);
      try {
        final source = await localDatabase.database;
        await source.transaction((transaction) async {
          for (var index = 0; index < 3; index++) {
            final suffix = (index + 1).toString();
            await transaction.insert('cached_students', {
              'id': 'multi-row-student-$suffix',
              'school_id': 'multi-row-school',
              'admission_number': 'MULTI-$suffix',
              'display_name': index == 1 ? 'Synthetic learner two' : 'Learner $suffix',
              'class_id': index == 1 ? null : 'multi-row-class',
              'student_status': index == 2 ? 'inactive' : 'active',
              'updated_at': '2026-12-04T08:0$index:00.000Z',
            });
            await transaction.insert('cached_fee_invoices', {
              'id': 'multi-row-invoice-$suffix',
              'school_id': 'multi-row-school',
              'student_id': 'multi-row-student-$suffix',
              'invoice_number': 'MULTI-INV-$suffix',
              'description': index == 1 ? '' : 'Synthetic invoice $suffix',
              'amount_due_pesewas': 10000 + index * 2500,
              'amount_paid_pesewas': index * 1000,
              'balance_pesewas': 10000 + index * 1500,
              'currency': 'GHS',
              'status': 'issued',
              'due_date': index == 2 ? null : '2026-12-${10 + index}',
              'updated_at': '2026-12-04T08:0$index:00.000Z',
            });
            await transaction.insert('fee_payment_drafts', {
              'id': 'multi-row-payment-$suffix',
              'school_id': 'multi-row-school',
              'invoice_id': 'multi-row-invoice-$suffix',
              'amount_paid_pesewas': 1000 + index * 250,
              'payment_method': index == 2 ? 'mobile_money_manual' : 'cash',
              'reference_note': index == 1 ? null : 'synthetic-reference-$suffix',
              'operation_id': 'multi-row-fee-operation-$suffix',
              'receipt_number': index == 0 ? null : 'SYN-RECEIPT-$suffix',
              'received_at_device': '2026-12-04T08:0$index:00.000Z',
              'sync_state': const ['pending', 'failed', 'synced'][index],
              'created_at': '2026-12-04T08:0$index:00.000Z',
              'updated_at': '2026-12-04T08:0$index:00.000Z',
            });
            await transaction.insert('student_result_drafts', {
              'id': 'multi-row-result-$suffix',
              'school_id': 'multi-row-school',
              'actor_user_id': 'multi-row-teacher',
              'student_id': 'multi-row-student-$suffix',
              'class_id': 'multi-row-class',
              'subject_id': 'multi-row-subject',
              'term_id': 'multi-row-term',
              'assessment_name': 'Synthetic assessment $suffix',
              'score': index * 12.5,
              'maximum_score': 100.0,
              'teacher_comment': index == 1 ? '' : 'Synthetic comment $suffix',
              'result_status': 'draft',
              'operation_id': 'multi-row-result-operation-$suffix',
              'sync_state': const ['pending', 'failed', 'conflict'][index],
              'created_at': '2026-12-04T08:0$index:00.000Z',
              'updated_at': '2026-12-04T08:0$index:00.000Z',
            });
            await transaction.insert('sync_outbox', {
              'operation_id': 'multi-row-outbox-operation-$suffix',
              'school_id': 'multi-row-school',
              'actor_user_id': 'multi-row-teacher',
              'entity_type': 'synthetic_test',
              'entity_id': 'multi-row-entity-$suffix',
              'operation_type': 'create',
              'payload_json': jsonEncode({
                'index': index,
                'pending': index == 0,
                'note': index == 1 ? '' : null,
              }),
              'schema_version': LocalDatabase.schemaVersion,
              'created_at_device': '2026-12-04T08:0$index:00.000Z',
              'sync_state': const ['pending', 'failed', 'synced'][index],
              'retry_count': index,
              'last_error': index == 1 ? 'synthetic retry failure' : null,
            });
          }
        });

        const tables = <String>[
          'cached_students',
          'cached_fee_invoices',
          'fee_payment_drafts',
          'student_result_drafts',
          'sync_outbox',
        ];
        final expectedRows = await _readRows(source, tables);
        for (final table in tables) {
          expect(expectedRows[table], hasLength(3), reason: table);
        }
        expect(
          expectedRows['cached_students']!.any((row) => row['class_id'] == null),
          isTrue,
        );
        expect(
          expectedRows['cached_fee_invoices']!.any((row) => row['description'] == ''),
          isTrue,
        );
        expect(
          expectedRows['sync_outbox']!.any((row) => row['last_error'] == null),
          isTrue,
        );
        expect(
          expectedRows['student_result_drafts']!.any((row) => row['score'] == 0.0),
          isTrue,
        );

        final schemaVersion = (await source.rawQuery('PRAGMA user_version'))
            .single.values.single;
        await source.rawQuery('PRAGMA wal_checkpoint(FULL)');
        await localDatabase.close();

        final exporter = await cipher.openDatabase(sourcePath);
        try {
          await exporter.execute(
            'ATTACH DATABASE ${_sqlString(encryptedPath)} '
            'AS encrypted KEY ${_sqlString(encryptionKey)}',
          );
          try {
            await exporter.rawQuery("SELECT sqlcipher_export('encrypted')");
            await exporter.execute(
              'PRAGMA encrypted.user_version = $schemaVersion',
            );
          } finally {
            await exporter.execute('DETACH DATABASE encrypted');
          }
        } finally {
          await exporter.close();
        }

        final encrypted = await cipher.openDatabase(
          encryptedPath,
          password: encryptionKey,
        );
        try {
          expect(await _readRows(encrypted, tables), equals(expectedRows));
          expect(
            (await encrypted.rawQuery('PRAGMA user_version')).single.values.single,
            schemaVersion,
          );
          expect(
            (await encrypted.rawQuery('PRAGMA integrity_check')).single.values.single,
            'ok',
          );
          expect(await encrypted.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        } finally {
          await encrypted.close();
        }

        // The source is retained and every tested row remains readable.
        final original = await plain.openDatabase(sourcePath, readOnly: true);
        try {
          expect(await _readRows(original, tables), equals(expectedRows));
        } finally {
          await original.close();
        }

        // The encrypted target must reject a normal SQLite reader.
        await expectLater(
          () async {
            final reader = await plain.openDatabase(
              encryptedPath,
              readOnly: true,
            );
            try {
              await reader.query('cached_students');
            } finally {
              await reader.close();
            }
          },
          throwsA(anything),
        );
      } finally {
        await localDatabase.close();
        await plain.deleteDatabase(sourcePath);
        await plain.deleteDatabase(encryptedPath);
      }
    },
  );
}

Future<Map<String, List<Map<String, Object?>>>> _readRows(
  plain.Database database,
  List<String> tables,
) async {
  final result = <String, List<Map<String, Object?>>>{};
  for (final table in tables) {
    final rows = await database.query(table);
    final normalized = rows.map((row) {
      final columns = row.keys.toList()..sort();
      return <String, Object?>{
        for (final column in columns) column: row[column],
      };
    }).toList();
    normalized.sort(
      (left, right) => jsonEncode(left).compareTo(jsonEncode(right)),
    );
    result[table] = normalized;
  }
  return result;
}

String _sqlString(String value) => "'${value.replaceAll("'", "''")}'";
