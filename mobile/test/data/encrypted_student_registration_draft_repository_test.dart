import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:lion_of_judah_school_connect/auth/session_token_store.dart';
import 'package:lion_of_judah_school_connect/data/encrypted_student_registration_draft_repository.dart';
import 'package:lion_of_judah_school_connect/data/local_database.dart';

class MemorySecureStorage implements SecureKeyValueStorage {
  final Map<String, String> values = {};
  @override
  Future<String?> read({required String key}) async => values[key];
  @override
  Future<void> write({required String key, required String value}) async {
    values[key] = value;
  }
  @override
  Future<void> delete({required String key}) async {
    values.remove(key);
  }
}

void main() {
  late Database rawDatabase;
  late MemorySecureStorage secureStorage;
  late EncryptedStudentRegistrationDraftRepository repository;

  setUp(() async {
    sqfliteFfiInit();
    rawDatabase = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await rawDatabase.execute('''
      CREATE TABLE encrypted_student_registration_drafts (
        id TEXT PRIMARY KEY, school_id TEXT NOT NULL, actor_user_id TEXT NOT NULL,
        operation_id TEXT NOT NULL UNIQUE, encrypted_payload TEXT NOT NULL,
        nonce TEXT NOT NULL, mac TEXT NOT NULL, created_at TEXT NOT NULL,
        sync_state TEXT NOT NULL DEFAULT 'pending'
      )
    ''');
    secureStorage = MemorySecureStorage();
    repository = EncryptedStudentRegistrationDraftRepository(
      localDatabase: LocalDatabase.forTesting(rawDatabase),
      secureStorage: secureStorage,
    );
  });

  tearDown(() async => rawDatabase.close());

  test('encrypts personal fields at rest and can read the draft back', () async {
    await repository.saveDraft(
      schoolId: 'school-1', actorUserId: 'staff-1',
      admissionNumber: 'LOJ-001', displayName: 'Ama Example', classId: 'class-1',
    );
    final rows = await rawDatabase.query('encrypted_student_registration_drafts');
    expect(rows, hasLength(1));
    expect(rows.single['encrypted_payload'], isNot(contains('Ama Example')));
    expect(rows.single['encrypted_payload'], isNot(contains('LOJ-001')));
    expect(secureStorage.values, hasLength(1));

    final drafts = await repository.pendingDrafts(
      schoolId: 'school-1', actorUserId: 'staff-1',
    );
    expect(drafts, hasLength(1));
    expect(drafts.single.displayName, 'Ama Example');
    expect(drafts.single.admissionNumber, 'LOJ-001');
    expect(drafts.single.classId, 'class-1');
  });

  test('marks a draft accepted only after server confirmation and keeps its encrypted record', () async {
    await repository.saveDraft(
      schoolId: 'school-1',
      actorUserId: 'staff-1',
      admissionNumber: 'LOJ-005',
      displayName: 'Synthetic Learner',
    );
    final drafts = await repository.pendingDrafts(
      schoolId: 'school-1',
      actorUserId: 'staff-1',
    );
    expect(drafts, hasLength(1));
    final operationId = drafts.single.operationId;
    expect(operationId, matches(RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}
    await repository.saveDraft(
      schoolId: 'school-1', actorUserId: 'staff-1',
      admissionNumber: 'LOJ-002', displayName: 'Kojo Example',
    );
    expect(await repository.pendingDrafts(
      schoolId: 'school-1', actorUserId: 'staff-2',
    ), isEmpty);
  });

  test('rejects missing account identity and blank student details', () async {
    await expectLater(
      repository.saveDraft(
        schoolId: 'school-1', actorUserId: ' ',
        admissionNumber: 'LOJ-003', displayName: 'Student',
      ),
      throwsArgumentError,
    );
    await expectLater(
      repository.saveDraft(
        schoolId: 'school-1', actorUserId: 'staff-1',
        admissionNumber: ' ', displayName: 'Student',
      ),
      throwsArgumentError,
    );
    expect(await rawDatabase.query('encrypted_student_registration_drafts'), isEmpty);
  });

  test('fails closed if the secure key is missing after drafts were saved', () async {
    await repository.saveDraft(
      schoolId: 'school-1', actorUserId: 'staff-1',
      admissionNumber: 'LOJ-004', displayName: 'Esi Example',
    );
    secureStorage.values.clear();
    await expectLater(
      repository.pendingDrafts(schoolId: 'school-1', actorUserId: 'staff-1'),
      throwsA(isA<StateError>()),
    );
  });
},
    )));

    await repository.markAccepted(
      schoolId: 'school-1',
      actorUserId: 'staff-1',
      operationId: operationId,
    );

    expect(await repository.pendingDrafts(
      schoolId: 'school-1',
      actorUserId: 'staff-1',
    ), isEmpty);
    final retained = await rawDatabase.query(
      'encrypted_student_registration_drafts',
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    expect(retained, hasLength(1));
    expect(retained.single['sync_state'], 'accepted');
    expect(retained.single['encrypted_payload'], isNot(contains('Synthetic Learner')));
  });

  test('does not expose another staff account drafts', () async {
    await repository.saveDraft(
      schoolId: 'school-1', actorUserId: 'staff-1',
      admissionNumber: 'LOJ-002', displayName: 'Kojo Example',
    );
    expect(await repository.pendingDrafts(
      schoolId: 'school-1', actorUserId: 'staff-2',
    ), isEmpty);
  });

  test('rejects missing account identity and blank student details', () async {
    await expectLater(
      repository.saveDraft(
        schoolId: 'school-1', actorUserId: ' ',
        admissionNumber: 'LOJ-003', displayName: 'Student',
      ),
      throwsArgumentError,
    );
    await expectLater(
      repository.saveDraft(
        schoolId: 'school-1', actorUserId: 'staff-1',
        admissionNumber: ' ', displayName: 'Student',
      ),
      throwsArgumentError,
    );
    expect(await rawDatabase.query('encrypted_student_registration_drafts'), isEmpty);
  });

  test('fails closed if the secure key is missing after drafts were saved', () async {
    await repository.saveDraft(
      schoolId: 'school-1', actorUserId: 'staff-1',
      admissionNumber: 'LOJ-004', displayName: 'Esi Example',
    );
    secureStorage.values.clear();
    await expectLater(
      repository.pendingDrafts(schoolId: 'school-1', actorUserId: 'staff-1'),
      throwsA(isA<StateError>()),
    );
  });
}