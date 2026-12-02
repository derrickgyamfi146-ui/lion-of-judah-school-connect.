import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../auth/school_api_client.dart';
import 'local_database.dart';

class StudentResultDraftRepository {
  StudentResultDraftRepository({
    LocalDatabase? localDatabase,
    Uuid? uuid,
  })  : _database = localDatabase ?? LocalDatabase.instance,
        _uuid = uuid ?? const Uuid();

  final LocalDatabase _database;
  final Uuid _uuid;

  String newOperationId() => _uuid.v4();

  Future<String> save({
    required String schoolId,
    required String actorUserId,
    required String studentId,
    required String classId,
    required String subjectId,
    required String termId,
    required String assessmentName,
    required double score,
    required double maximumScore,
    required String teacherComment,
    required bool publishWhenSynced,
  }) async {
    for (final value in [schoolId, actorUserId, studentId, classId, subjectId, termId]) {
      if (value.trim().isEmpty) throw ArgumentError('Result references cannot be empty.');
    }
    final name = assessmentName.trim();
    final comment = teacherComment.trim();
    if (name.isEmpty || name.length > 180 || comment.length > 2000 ||
        !score.isFinite || !maximumScore.isFinite ||
        score < 0 || maximumScore <= 0 || score > maximumScore) {
      throw ArgumentError('Check the assessment and score.');
    }
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final draftId = _uuid.v4();
    final operationId = _uuid.v4();
    await db.transaction((txn) async {
      await txn.insert('student_result_drafts', {
        'id': draftId,
        'school_id': schoolId,
        'actor_user_id': actorUserId,
        'student_id': studentId,
        'class_id': classId,
        'subject_id': subjectId,
        'term_id': termId,
        'assessment_name': name,
        'score': score,
        'maximum_score': maximumScore,
        'teacher_comment': comment,
        'result_status': publishWhenSynced ? 'published' : 'draft',
        'operation_id': operationId,
        'sync_state': 'pending',
        'created_at': now,
        'updated_at': now,
      });
      await txn.insert('sync_outbox', {
        'operation_id': operationId,
        'school_id': schoolId,
        'actor_user_id': actorUserId,
        'entity_type': 'student_result',
        'entity_id': draftId,
        'operation_type': 'student.result.create',
        'payload_json': jsonEncode({
          'operationId': operationId,
          'studentId': studentId,
          'classId': classId,
          'subjectId': subjectId,
          'termId': termId,
          'assessmentName': name,
          'score': score,
          'maximumScore': maximumScore,
          'teacherComment': comment,
          'status': publishWhenSynced ? 'published' : 'draft',
        }),
        'schema_version': 1,
        'created_at_device': now,
        'sync_state': 'pending',
      });
    });
    return operationId;
  }

  Future<List<Map<String, Object?>>> pending({
    required String schoolId,
    required String actorUserId,
    int limit = 100,
  }) async {
    final db = await _database.database;
    return db.query(
      'student_result_drafts',
      where: "school_id = ? AND actor_user_id = ? AND sync_state = 'pending'",
      whereArgs: [schoolId, actorUserId],
      orderBy: 'created_at ASC',
      limit: limit,
    );
  }

  Future<int> pendingCount({
    required String schoolId,
    required String actorUserId,
  }) async => (await pending(schoolId: schoolId, actorUserId: actorUserId)).length;

  Future<int> conflictCount({
    required String schoolId,
    required String actorUserId,
  }) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS total FROM student_result_drafts WHERE school_id = ? AND actor_user_id = ? AND sync_state = 'conflict'",
      [schoolId, actorUserId],
    );
    return (rows.first['total'] as int?) ?? 0;
  }

  Future<void> markSynced({
    required String schoolId,
    required String actorUserId,
    required String operationId,
    required String serverResultId,
  }) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      final changed = await txn.update(
        'student_result_drafts',
        {
          'server_result_id': serverResultId,
          'sync_state': 'synced',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: "school_id = ? AND actor_user_id = ? AND operation_id = ? AND sync_state = 'pending'",
        whereArgs: [schoolId, actorUserId, operationId],
      );
      if (changed == 1) {
        await txn.update(
          'sync_outbox',
          {'sync_state': 'synced'},
          where: 'operation_id = ? AND school_id = ? AND actor_user_id = ?',
          whereArgs: [operationId, schoolId, actorUserId],
        );
      }
    });
  }

  Future<void> markConflict({
    required String schoolId,
    required String actorUserId,
    required String operationId,
    required String reason,
  }) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.update(
        'student_result_drafts',
        {'sync_state': 'conflict', 'updated_at': DateTime.now().toUtc().toIso8601String()},
        where: "school_id = ? AND actor_user_id = ? AND operation_id = ? AND sync_state = 'pending'",
        whereArgs: [schoolId, actorUserId, operationId],
      );
      await txn.update(
        'sync_outbox',
        {'sync_state': 'conflict', 'last_error': reason},
        where: 'operation_id = ? AND school_id = ? AND actor_user_id = ?',
        whereArgs: [operationId, schoolId, actorUserId],
      );
    });
  }
}

class StudentResultSyncReport {
  const StudentResultSyncReport({required this.synced, required this.conflicts, required this.remaining});
  final int synced;
  final int conflicts;
  final int remaining;
}

class StudentResultSyncCoordinator {
  const StudentResultSyncCoordinator({
    required this.repository,
    required this.api,
  });

  final StudentResultDraftRepository repository;
  final SchoolApiClient api;

  Future<StudentResultSyncReport> syncPending({
    required String schoolId,
    required String actorUserId,
  }) async {
    final drafts = await repository.pending(schoolId: schoolId, actorUserId: actorUserId);
    var synced = 0;
    var conflicts = 0;
    for (final draft in drafts) {
      final operationId = draft['operation_id'] as String;
      try {
        final response = await api.createStudentResult(
          schoolId: schoolId,
          studentId: draft['student_id'] as String,
          classId: draft['class_id'] as String,
          subjectId: draft['subject_id'] as String,
          termId: draft['term_id'] as String,
          assessmentName: draft['assessment_name'] as String,
          score: (draft['score'] as num).toDouble(),
          maximumScore: (draft['maximum_score'] as num).toDouble(),
          teacherComment: draft['teacher_comment'] as String,
          publish: draft['result_status'] == 'published',
          operationId: operationId,
        );
        final resultId = response['id'];
        if (resultId is! String || resultId.isEmpty) {
          throw const SchoolApiException('invalid_result_response', 'Missing saved result ID.');
        }
        await repository.markSynced(
          schoolId: schoolId,
          actorUserId: actorUserId,
          operationId: operationId,
          serverResultId: resultId,
        );
        synced++;
      } on SchoolApiException catch (error) {
        if (error.statusCode == 400 || error.statusCode == 403 || error.statusCode == 409) {
          await repository.markConflict(
            schoolId: schoolId,
            actorUserId: actorUserId,
            operationId: operationId,
            reason: error.code,
          );
          conflicts++;
        }
        // Network, timeout and server errors stay pending and can be retried.
      }
    }
    final remaining = await repository.pendingCount(schoolId: schoolId, actorUserId: actorUserId);
    return StudentResultSyncReport(synced: synced, conflicts: conflicts, remaining: remaining);
  }
}
