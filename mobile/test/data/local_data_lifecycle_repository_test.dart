import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:lion_of_judah_school_connect/data/local_database.dart';
import 'package:lion_of_judah_school_connect/data/local_data_lifecycle_repository.dart';

void main() {
  late Database rawDatabase;
  late LocalDataLifecycleRepository repository;

  setUp(() async {
    sqfliteFfiInit();
    rawDatabase = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await rawDatabase.execute('''
      CREATE TABLE sync_outbox (
        operation_id TEXT PRIMARY KEY,
        actor_user_id TEXT NOT NULL,
        sync_state TEXT NOT NULL
      )
    ''');
    for (final table in [
      'cached_students',
      'cached_classes',
      'cached_fee_invoices',
      'cached_communications',
      'cached_guardian_data',
      'cached_result_entry_options',
      'attendance_drafts',
      'fee_payment_drafts',
      'student_result_drafts',
    ]) {
      await rawDatabase.execute('CREATE TABLE $table (id TEXT PRIMARY KEY)');
    }
    await rawDatabase.execute('''
      CREATE TABLE encrypted_student_registration_drafts (
        id TEXT PRIMARY KEY,
        actor_user_id TEXT NOT NULL,
        sync_state TEXT NOT NULL
      )
    ''');
    repository = LocalDataLifecycleRepository(
      database: LocalDatabase.forTesting(rawDatabase),
    );
  });

  tearDown(() async {
    await rawDatabase.close();
  });

  test('counts only outstanding work owned by the requested account', () async {
    await rawDatabase.insert('sync_outbox', {
      'operation_id': 'pending-a',
      'actor_user_id': 'user-a',
      'sync_state': 'pending',
    });
    await rawDatabase.insert('sync_outbox', {
      'operation_id': 'failed-a',
      'actor_user_id': 'user-a',
      'sync_state': 'failed',
    });
    await rawDatabase.insert('sync_outbox', {
      'operation_id': 'conflict-b',
      'actor_user_id': 'user-b',
      'sync_state': 'conflict',
    });
    await rawDatabase.insert('encrypted_student_registration_drafts', {
      'id': 'student-draft-a',
      'actor_user_id': 'user-a',
      'sync_state': 'pending',
    });
    await rawDatabase.insert('sync_outbox', {
      'operation_id': 'synced-a',
      'actor_user_id': 'user-a',
      'sync_state': 'synced',
    });

    expect(await repository.outstandingWorkCount(userId: 'user-a'), 3);
    expect(await repository.outstandingWorkCount(userId: 'user-b'), 1);
  });

  test('clears downloaded snapshots but preserves unfinished work', () async {
    for (final table in [
      'cached_students',
      'cached_classes',
      'cached_fee_invoices',
      'cached_communications',
      'cached_guardian_data',
      'cached_result_entry_options',
      'attendance_drafts',
      'fee_payment_drafts',
      'student_result_drafts',
    ]) {
      await rawDatabase.insert(table, {'id': 'row-$table'});
    }
    await rawDatabase.insert('encrypted_student_registration_drafts', {
      'id': 'queued-student-draft',
      'actor_user_id': 'user-a',
      'sync_state': 'pending',
    });
    await rawDatabase.insert('sync_outbox', {
      'operation_id': 'queued-work',
      'actor_user_id': 'user-a',
      'sync_state': 'pending',
    });

    await repository.clearCachedData();

    for (final table in [
      'cached_students',
      'cached_classes',
      'cached_fee_invoices',
      'cached_communications',
      'cached_guardian_data',
      'cached_result_entry_options',
    ]) {
      expect(await rawDatabase.query(table), isEmpty, reason: table);
    }
    expect(await rawDatabase.query('encrypted_student_registration_drafts'), hasLength(1));
    for (final table in [
      'attendance_drafts',
      'fee_payment_drafts',
      'student_result_drafts',
      'sync_outbox',
    ]) {
      expect(await rawDatabase.query(table), hasLength(1), reason: table);
    }
  });

  test('rolls back all cache deletion if one cache cannot be cleared', () async {
    await rawDatabase.insert('cached_students', {'id': 'private-roster'});
    await rawDatabase.insert('cached_classes', {'id': 'private-class'});
    await rawDatabase.execute('''
      CREATE TRIGGER prevent_class_cache_delete
      BEFORE DELETE ON cached_classes
      BEGIN
        SELECT RAISE(ABORT, 'simulated cache cleanup failure');
      END
    ''');

    await expectLater(repository.clearCachedData(), throwsA(isA<DatabaseException>()));

    // The transaction must restore even the earlier delete attempt.
    expect(await rawDatabase.query('cached_students'), hasLength(1));
    expect(await rawDatabase.query('cached_classes'), hasLength(1));
  });

  test('rejects an empty account identifier', () async {
    expect(
      () => repository.outstandingWorkCount(userId: '  '),
      throwsArgumentError,
    );
  });
}
