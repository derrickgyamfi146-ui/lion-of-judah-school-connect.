import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as plain;
import 'package:lion_of_judah_school_connect/data/local_database.dart';

/// Verifies the most recent app database migration without touching the
/// production database file. All records below are synthetic.
///
/// This is a focused v15 -> v16 upgrade regression test. It does not replace
/// the full older-version migration matrix or physical-device update testing.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'v15 to v16 app upgrade preserves cached records and pending work',
    (tester) async {
      final directory = await plain.getDatabasesPath();
      final databasePath = p.join(
        directory,
        'lion_school_connect.v15-upgrade-retention.poc.db',
      );

      await plain.deleteDatabase(databasePath);

      // Build a representative v15 database using the same version number
      // that an installed previous app release would have stored.
      final previousRelease = await plain.openDatabase(
        databasePath,
        version: 15,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE app_metadata (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE cached_students (
              id TEXT PRIMARY KEY,
              school_id TEXT NOT NULL,
              admission_number TEXT NOT NULL,
              display_name TEXT NOT NULL,
              class_id TEXT,
              student_status TEXT NOT NULL DEFAULT 'active',
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE sync_outbox (
              operation_id TEXT PRIMARY KEY,
              school_id TEXT NOT NULL,
              actor_user_id TEXT NOT NULL,
              entity_type TEXT NOT NULL,
              entity_id TEXT NOT NULL,
              operation_type TEXT NOT NULL,
              payload_json TEXT NOT NULL,
              schema_version INTEGER NOT NULL,
              created_at_device TEXT NOT NULL,
              sync_state TEXT NOT NULL,
              retry_count INTEGER NOT NULL,
              last_error TEXT
            )
          ''');
          await db.execute('''
            CREATE TABLE fee_payment_drafts (
              id TEXT PRIMARY KEY,
              school_id TEXT NOT NULL,
              invoice_id TEXT NOT NULL,
              amount_paid_pesewas INTEGER NOT NULL,
              payment_method TEXT NOT NULL,
              reference_note TEXT,
              operation_id TEXT NOT NULL UNIQUE,
              receipt_number TEXT,
              received_at_device TEXT NOT NULL,
              sync_state TEXT NOT NULL,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.insert('app_metadata', {
            'key': 'schema_version',
            'value': '15',
          });
        },
      );

      const studentId = 'student-upgrade-synthetic-1';
      const attendanceOperationId = 'operation-attendance-upgrade-synthetic-1';
      const feeOperationId = 'operation-fee-upgrade-synthetic-1';

      await previousRelease.transaction((txn) async {
        await txn.insert('cached_students', {
          'id': studentId,
          'school_id': 'school-upgrade-synthetic-1',
          'admission_number': 'UPGRADE-SYN-001',
          'display_name': 'Synthetic learner retained across update',
          'class_id': 'class-upgrade-synthetic-1',
          'updated_at': '2026-12-04T08:00:00.000Z',
        });
        await txn.insert('sync_outbox', {
          'operation_id': attendanceOperationId,
          'school_id': 'school-upgrade-synthetic-1',
          'actor_user_id': 'teacher-upgrade-synthetic-1',
          'entity_type': 'attendance',
          'entity_id': 'attendance-upgrade-synthetic-1',
          'operation_type': 'create',
          'payload_json': '{"status":"present","synthetic":true}',
          'schema_version': 15,
          'created_at_device': '2026-12-04T08:01:00.000Z',
          'sync_state': 'pending',
          'retry_count': 2,
          'last_error': 'synthetic network interruption',
        });
        await txn.insert('fee_payment_drafts', {
          'id': 'fee-payment-upgrade-synthetic-1',
          'school_id': 'school-upgrade-synthetic-1',
          'invoice_id': 'invoice-upgrade-synthetic-1',
          'amount_paid_pesewas': 2500,
          'payment_method': 'cash',
          'reference_note': 'synthetic-only',
          'operation_id': feeOperationId,
          'receipt_number': null,
          'received_at_device': '2026-12-04T08:02:00.000Z',
          'sync_state': 'pending',
          'created_at': '2026-12-04T08:02:00.000Z',
          'updated_at': '2026-12-04T08:02:00.000Z',
        });
      });

      final originalStudent = (await previousRelease.query(
        'cached_students',
        where: 'id = ?',
        whereArgs: [studentId],
      )).single;
      final originalAttendance = (await previousRelease.query(
        'sync_outbox',
        where: 'operation_id = ?',
        whereArgs: [attendanceOperationId],
      )).single;
      final originalFeeDraft = (await previousRelease.query(
        'fee_payment_drafts',
        where: 'operation_id = ?',
        whereArgs: [feeOperationId],
      )).single;

      expect(originalAttendance['sync_state'], 'pending');
      expect(originalFeeDraft['sync_state'], 'pending');
      await previousRelease.close();

      // Opening through the current app class invokes its v15 -> v16 migration.
      final currentRelease = LocalDatabase.forTestingAtPath(databasePath);
      try {
        final upgraded = await currentRelease.database;

        expect(LocalDatabase.schemaVersion, 16);
        expect(
          (await upgraded.rawQuery('PRAGMA user_version')).single.values.single,
          16,
        );
        expect(
          (await upgraded.query(
            'app_metadata',
            columns: ['value'],
            where: 'key = ?',
            whereArgs: ['schema_version'],
          )).single['value'],
          '16',
        );

        expect(
          (await upgraded.query(
            'cached_students',
            where: 'id = ?',
            whereArgs: [studentId],
          )).single,
          originalStudent,
        );
        expect(
          (await upgraded.query(
            'sync_outbox',
            where: 'operation_id = ?',
            whereArgs: [attendanceOperationId],
          )).single,
          originalAttendance,
        );
        expect(
          (await upgraded.query(
            'fee_payment_drafts',
            where: 'operation_id = ?',
            whereArgs: [feeOperationId],
          )).single,
          originalFeeDraft,
        );

        final newTable = await upgraded.rawQuery(
          "SELECT name FROM sqlite_master "
          "WHERE type = 'table' AND name = ?",
          ['encrypted_student_registration_drafts'],
        );
        expect(newTable, hasLength(1));

        // The migration must not falsely mark unsent work as completed.
        expect(
          (await upgraded.query(
            'sync_outbox',
            columns: ['sync_state', 'retry_count', 'last_error'],
            where: 'operation_id = ?',
            whereArgs: [attendanceOperationId],
          )).single,
          {
            'sync_state': 'pending',
            'retry_count': 2,
            'last_error': 'synthetic network interruption',
          },
        );
        expect(
          (await upgraded.query(
            'fee_payment_drafts',
            columns: ['sync_state', 'receipt_number'],
            where: 'operation_id = ?',
            whereArgs: [feeOperationId],
          )).single,
          {
            'sync_state': 'pending',
            'receipt_number': null,
          },
        );
      } finally {
        await currentRelease.close();
        await plain.deleteDatabase(databasePath);
      }
    },
  );
}
