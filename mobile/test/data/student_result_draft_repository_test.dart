import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/data/local_database.dart';
import 'package:lion_of_judah_school_connect/data/student_result_draft_repository.dart';

const schoolId = 'school-001';
const otherSchoolId = 'school-002';
const actorUserId = 'teacher-001';
const otherActorUserId = 'teacher-002';
const studentId = 'student-001';
const classId = 'class-001';
const subjectId = 'subject-001';
const termId = 'term-001';

Future<Database> _openDatabase() async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db.execute('''
    CREATE TABLE student_result_drafts (
      id TEXT PRIMARY KEY,
      school_id TEXT NOT NULL,
      actor_user_id TEXT NOT NULL,
      student_id TEXT NOT NULL,
      class_id TEXT NOT NULL,
      subject_id TEXT NOT NULL,
      term_id TEXT NOT NULL,
      assessment_name TEXT NOT NULL,
      score REAL NOT NULL CHECK(score >= 0),
      maximum_score REAL NOT NULL CHECK(maximum_score > 0 AND score <= maximum_score),
      teacher_comment TEXT NOT NULL DEFAULT '',
      result_status TEXT NOT NULL CHECK(result_status IN ('draft', 'published')),
      operation_id TEXT NOT NULL UNIQUE,
      server_result_id TEXT,
      sync_state TEXT NOT NULL DEFAULT 'pending'
        CHECK(sync_state IN ('pending', 'synced', 'failed', 'conflict')),
      created_at TEXT NOT NULL,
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
      retry_count INTEGER NOT NULL DEFAULT 0,
      last_error TEXT
    )
  ''');
  return db;
}

Future<Map<String, Object?>> _draft(
  Database db,
  String operationId,
) async {
  final rows = await db.query(
    'student_result_drafts',
    where: 'operation_id = ?',
    whereArgs: [operationId],
  );
  return rows.single;
}

Future<Map<String, Object?>> _outbox(
  Database db,
  String operationId,
) async {
  final rows = await db.query(
    'sync_outbox',
    where: 'operation_id = ?',
    whereArgs: [operationId],
  );
  return rows.single;
}

void main() {
  late Database rawDatabase;
  late LocalDatabase localDatabase;
  late StudentResultDraftRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    rawDatabase = await _openDatabase();
    localDatabase = LocalDatabase.forTesting(rawDatabase);
    repository = StudentResultDraftRepository(localDatabase: localDatabase);
  });

  tearDown(() async {
    await rawDatabase.close();
  });

  group('StudentResultDraftRepository', () {
    test('saves the result draft and sync-outbox operation together', () async {
      final operationId = await repository.save(
        schoolId: schoolId,
        actorUserId: actorUserId,
        studentId: studentId,
        classId: classId,
        subjectId: subjectId,
        termId: termId,
        assessmentName: 'Mid-term examination',
        score: 76,
        maximumScore: 100,
        teacherComment: 'Good progress',
        publishWhenSynced: false,
      );

      final draft = await _draft(rawDatabase, operationId);
      final outbox = await _outbox(rawDatabase, operationId);
      final payload = jsonDecode(outbox['payload_json'] as String)
          as Map<String, Object?>;

      expect(draft['school_id'], schoolId);
      expect(draft['actor_user_id'], actorUserId);
      expect(draft['result_status'], 'draft');
      expect(draft['sync_state'], 'pending');
      expect(outbox['school_id'], schoolId);
      expect(outbox['actor_user_id'], actorUserId);
      expect(outbox['entity_type'], 'student_result');
      expect(outbox['operation_type'], 'student.result.create');
      expect(outbox['sync_state'], 'pending');
      expect(payload['operationId'], operationId);
      expect(payload['studentId'], studentId);
      expect(payload['classId'], classId);
      expect(payload['subjectId'], subjectId);
      expect(payload['termId'], termId);
      expect(payload['assessmentName'], 'Mid-term examination');
      expect(payload['score'], 76);
      expect(payload['maximumScore'], 100);
      expect(payload['status'], 'draft');
      expect(payload.containsKey('actorUserId'), isFalse);
      expect(payload.containsKey('actor_user_id'), isFalse);
    });

    test('returns only drafts for the requested school and signed-in teacher',
        () async {
      await repository.save(
        schoolId: schoolId,
        actorUserId: actorUserId,
        studentId: studentId,
        classId: classId,
        subjectId: subjectId,
        termId: termId,
        assessmentName: 'Teacher one',
        score: 50,
        maximumScore: 100,
        teacherComment: '',
        publishWhenSynced: false,
      );
      await repository.save(
        schoolId: schoolId,
        actorUserId: otherActorUserId,
        studentId: studentId,
        classId: classId,
        subjectId: subjectId,
        termId: termId,
        assessmentName: 'Other teacher',
        score: 60,
        maximumScore: 100,
        teacherComment: '',
        publishWhenSynced: false,
      );
      await repository.save(
        schoolId: otherSchoolId,
        actorUserId: actorUserId,
        studentId: studentId,
        classId: classId,
        subjectId: subjectId,
        termId: termId,
        assessmentName: 'Other school',
        score: 70,
        maximumScore: 100,
        teacherComment: '',
        publishWhenSynced: false,
      );

      final pending = await repository.pending(
        schoolId: schoolId,
        actorUserId: actorUserId,
      );

      expect(pending, hasLength(1));
      expect(pending.single['assessment_name'], 'Teacher one');
    });

    test('rejects invalid scores without writing either local row', () async {
      await expectLater(
        repository.save(
          schoolId: schoolId,
          actorUserId: actorUserId,
          studentId: studentId,
          classId: classId,
          subjectId: subjectId,
          termId: termId,
          assessmentName: 'Invalid score',
          score: 101,
          maximumScore: 100,
          teacherComment: '',
          publishWhenSynced: false,
        ),
        throwsArgumentError,
      );

      expect(await rawDatabase.query('student_result_drafts'), isEmpty);
      expect(await rawDatabase.query('sync_outbox'), isEmpty);
    });
  });

  group('StudentResultSyncCoordinator', () {
    test('syncs a publish-when-online draft and stores the server result ID',
        () async {
      final operationId = await repository.save(
        schoolId: schoolId,
        actorUserId: actorUserId,
        studentId: studentId,
        classId: classId,
        subjectId: subjectId,
        termId: termId,
        assessmentName: 'Final examination',
        score: 88,
        maximumScore: 100,
        teacherComment: 'Excellent work',
        publishWhenSynced: true,
      );
      var tokenCalls = 0;
      var requestCalls = 0;
      final api = SchoolApiClient(
        baseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async {
          tokenCalls++;
          return ' test-teacher-token ';
        },
        client: MockClient((request) async {
          requestCalls++;
          expect(request.method, 'POST');
          expect(
            request.url,
            Uri.parse('https://school.example/v1/schools/$schoolId/results'),
          );
          expect(request.headers['authorization'], 'Bearer test-teacher-token');
          expect(request.headers['content-type'], 'application/json');
          final body = jsonDecode(request.body) as Map<String, Object?>;
          expect(body['operationId'], operationId);
          expect(body['studentId'], studentId);
          expect(body['classId'], classId);
          expect(body['subjectId'], subjectId);
          expect(body['termId'], termId);
          expect(body['assessmentName'], 'Final examination');
          expect(body['score'], 88);
          expect(body['maximumScore'], 100);
          expect(body['teacherComment'], 'Excellent work');
          expect(body['status'], 'published');
          expect(body.containsKey('actorUserId'), isFalse);
          expect(body.containsKey('actor_user_id'), isFalse);
          return http.Response(
            jsonEncode({'id': 'server-result-001', 'status': 'published'}),
            201,
          );
        }),
      );

      final report = await StudentResultSyncCoordinator(
        repository: repository,
        api: api,
      ).syncPending(schoolId: schoolId, actorUserId: actorUserId);

      expect(tokenCalls, 1);
      expect(requestCalls, 1);
      expect(report.synced, 1);
      expect(report.conflicts, 0);
      expect(report.remaining, 0);
      final draft = await _draft(rawDatabase, operationId);
      final outbox = await _outbox(rawDatabase, operationId);
      expect(draft['sync_state'], 'synced');
      expect(draft['result_status'], 'published');
      expect(draft['server_result_id'], 'server-result-001');
      expect(outbox['sync_state'], 'synced');
      api.close();
    });

    test('keeps a draft pending when the server is temporarily unavailable',
        () async {
      final operationId = await repository.save(
        schoolId: schoolId,
        actorUserId: actorUserId,
        studentId: studentId,
        classId: classId,
        subjectId: subjectId,
        termId: termId,
        assessmentName: 'Class test',
        score: 42,
        maximumScore: 50,
        teacherComment: '',
        publishWhenSynced: false,
      );
      final api = SchoolApiClient(
        baseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        client: MockClient((_) async => http.Response(
          jsonEncode({'code': 'SERVICE_UNAVAILABLE'}),
          503,
        )),
      );

      final report = await StudentResultSyncCoordinator(
        repository: repository,
        api: api,
      ).syncPending(schoolId: schoolId, actorUserId: actorUserId);

      expect(report.synced, 0);
      expect(report.conflicts, 0);
      expect(report.remaining, 1);
      expect((await _draft(rawDatabase, operationId))['sync_state'], 'pending');
      expect((await _outbox(rawDatabase, operationId))['sync_state'], 'pending');
      api.close();
    });

    test('marks an authorization or data conflict for teacher attention',
        () async {
      final operationId = await repository.save(
        schoolId: schoolId,
        actorUserId: actorUserId,
        studentId: studentId,
        classId: classId,
        subjectId: subjectId,
        termId: termId,
        assessmentName: 'Restricted class test',
        score: 40,
        maximumScore: 50,
        teacherComment: '',
        publishWhenSynced: false,
      );
      final api = SchoolApiClient(
        baseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        client: MockClient((_) async => http.Response(
          jsonEncode({'code': 'NOT_AUTHORIZED_FOR_CLASS'}),
          403,
        )),
      );

      final report = await StudentResultSyncCoordinator(
        repository: repository,
        api: api,
      ).syncPending(schoolId: schoolId, actorUserId: actorUserId);

      expect(report.synced, 0);
      expect(report.conflicts, 1);
      expect(report.remaining, 0);
      expect((await _draft(rawDatabase, operationId))['sync_state'], 'conflict');
      expect((await _outbox(rawDatabase, operationId))['sync_state'], 'conflict');
      expect(
        (await _outbox(rawDatabase, operationId))['last_error'],
        'NOT_AUTHORIZED_FOR_CLASS',
      );
      api.close();
    });

    test('does not mark a result synced when the success response is incomplete',
        () async {
      final operationId = await repository.save(
        schoolId: schoolId,
        actorUserId: actorUserId,
        studentId: studentId,
        classId: classId,
        subjectId: subjectId,
        termId: termId,
        assessmentName: 'Incomplete response test',
        score: 30,
        maximumScore: 40,
        teacherComment: '',
        publishWhenSynced: false,
      );
      final api = SchoolApiClient(
        baseUri: Uri.parse('https://school.example'),
        accessTokenProvider: () async => 'test-token',
        client: MockClient((_) async => http.Response(
          jsonEncode({'status': 'draft'}),
          201,
        )),
      );

      final report = await StudentResultSyncCoordinator(
        repository: repository,
        api: api,
      ).syncPending(schoolId: schoolId, actorUserId: actorUserId);

      expect(report.synced, 0);
      expect(report.conflicts, 0);
      expect(report.remaining, 1);
      expect((await _draft(rawDatabase, operationId))['sync_state'], 'pending');
      expect((await _outbox(rawDatabase, operationId))['sync_state'], 'pending');
      api.close();
    });
  });
}
