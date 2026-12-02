import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'local_database.dart';

enum AttendanceStatus { present, absent, late, excused }

extension AttendanceStatusValue on AttendanceStatus {
  String get value => name;
}

class AttendanceRepository {
  AttendanceRepository({
    LocalDatabase? localDatabase,
    Uuid? uuid,
  })  : _localDatabase = localDatabase ?? LocalDatabase.instance,
        _uuid = uuid ?? const Uuid();

  final LocalDatabase _localDatabase;
  final Uuid _uuid;

  /// Saves one attendance record and its sync operation in a single
  /// transaction. Returns false if that student already has a record for
  /// this school, class and date.
  ///
  /// This method is for a user who has already been authenticated and whose
  /// class assignment was previously downloaded from the trusted server.
  /// The server MUST re-check the user's current permissions on sync.
  Future<bool> saveAttendanceDraft({
    required String schoolId,
    required String actorUserId,
    required String studentId,
    required String classId,
    required DateTime attendanceDate,
    required AttendanceStatus status,
    String? reason,
  }) async {
    _requireText(schoolId, 'schoolId');
    _requireText(actorUserId, 'actorUserId');
    _requireText(studentId, 'studentId');
    _requireText(classId, 'classId');

    final db = await _localDatabase.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final date = _dateOnly(attendanceDate);
    final draftId = _uuid.v4();
    final operationId = _uuid.v4();
    final cleanReason = reason?.trim();
    final payload = <String, Object?>{
      'attendance_id': draftId,
      'school_id': schoolId,
      'student_id': studentId,
      'class_id': classId,
      'attendance_date': date,
      'status': status.value,
      'reason': cleanReason == null || cleanReason.isEmpty ? null : cleanReason,
      'created_at_device': now,
    };

    return db.transaction((txn) async {
      final existing = await txn.query(
        'attendance_drafts',
        columns: ['id'],
        where: 'school_id = ? AND student_id = ? AND class_id = ? AND attendance_date = ?',
        whereArgs: [schoolId, studentId, classId, date],
        limit: 1,
      );
      if (existing.isNotEmpty) return false;

      await txn.insert('attendance_drafts', {
        'id': draftId,
        'school_id': schoolId,
        'student_id': studentId,
        'class_id': classId,
        'attendance_date': date,
        'status': status.value,
        'reason': payload['reason'],
        'operation_id': operationId,
        'sync_state': 'pending',
        'created_at': now,
        'updated_at': now,
      });

      await txn.insert('sync_outbox', {
        'operation_id': operationId,
        'school_id': schoolId,
        'actor_user_id': actorUserId,
        'entity_type': 'attendance',
        'entity_id': draftId,
        'operation_type': 'create',
        'payload_json': jsonEncode(payload),
        'schema_version': 1,
        'created_at_device': now,
        'sync_state': 'pending',
      });

      return true;
    });
  }

  /// Saves a whole class register atomically. Existing student/date records
  /// are left untouched and counted as alreadyRecorded.
  Future<AttendanceBatchResult> saveAttendanceBatch({
    required String schoolId,
    required String actorUserId,
    required String classId,
    required DateTime attendanceDate,
    required List<AttendanceEntryInput> entries,
  }) async {
    _requireText(schoolId, 'schoolId');
    _requireText(actorUserId, 'actorUserId');
    _requireText(classId, 'classId');
    if (entries.isEmpty) {
      throw ArgumentError.value(entries, 'entries', 'At least one student is required');
    }
    final ids = entries.map((entry) => entry.studentId.trim()).toList();
    if (ids.any((id) => id.isEmpty)) {
      throw ArgumentError.value(entries, 'entries', 'Student IDs must not be empty');
    }
    if (ids.toSet().length != ids.length) {
      throw ArgumentError.value(entries, 'entries', 'A student may appear only once');
    }

    final db = await _localDatabase.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final date = _dateOnly(attendanceDate);
    return db.transaction((txn) async {
      var saved = 0;
      var alreadyRecorded = 0;
      for (final entry in entries) {
        final studentId = entry.studentId.trim();
        final existing = await txn.query(
          'attendance_drafts',
          columns: ['id'],
          where: 'school_id = ? AND student_id = ? AND class_id = ? AND attendance_date = ?',
          whereArgs: [schoolId, studentId, classId, date],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          alreadyRecorded++;
          continue;
        }

        final draftId = _uuid.v4();
        final operationId = _uuid.v4();
        final cleanReason = entry.reason?.trim();
        final reason = cleanReason == null || cleanReason.isEmpty ? null : cleanReason;
        final payload = <String, Object?>{
          'attendance_id': draftId,
          'school_id': schoolId,
          'student_id': studentId,
          'class_id': classId,
          'attendance_date': date,
          'status': entry.status.value,
          'reason': reason,
          'created_at_device': now,
        };

        await txn.insert('attendance_drafts', {
          'id': draftId,
          'school_id': schoolId,
          'student_id': studentId,
          'class_id': classId,
          'attendance_date': date,
          'status': entry.status.value,
          'reason': reason,
          'operation_id': operationId,
          'sync_state': 'pending',
          'created_at': now,
          'updated_at': now,
        });
        await txn.insert('sync_outbox', {
          'operation_id': operationId,
          'school_id': schoolId,
          'actor_user_id': actorUserId,
          'entity_type': 'attendance',
          'entity_id': draftId,
          'operation_type': 'create',
          'payload_json': jsonEncode(payload),
          'schema_version': 1,
          'created_at_device': now,
          'sync_state': 'pending',
        });
        saved++;
      }
      return AttendanceBatchResult(
        saved: saved,
        alreadyRecorded: alreadyRecorded,
      );
    });
  }

  Future<List<Map<String, Object?>>> draftsForDate({
    required String schoolId,
    required String classId,
    required DateTime attendanceDate,
  }) async {
    _requireText(schoolId, 'schoolId');
    _requireText(classId, 'classId');
    final db = await _localDatabase.database;
    return db.query(
      'attendance_drafts',
      where: 'school_id = ? AND class_id = ? AND attendance_date = ?',
      whereArgs: [schoolId, classId, _dateOnly(attendanceDate)],
      orderBy: 'created_at ASC',
    );
  }

  Future<List<Map<String, Object?>>> pendingOutbox({
    required String schoolId,
    required String actorUserId,
    int limit = 50,
  }) async {
    _requireText(schoolId, 'schoolId');
    _requireText(actorUserId, 'actorUserId');
    if (limit < 1 || limit > 200) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 200');
    }

    final db = await _localDatabase.database;
    return db.query(
      'sync_outbox',
      where: "school_id = ? AND actor_user_id = ? AND sync_state = 'pending'",
      whereArgs: [schoolId, actorUserId],
      orderBy: 'created_at_device ASC',
      limit: limit,
    );
  }

  static String _dateOnly(DateTime value) {
    final local = DateTime(value.year, value.month, value.day);
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  static void _requireText(String value, String field) {
    if (value.trim().isEmpty) {
      throw ArgumentError.value(value, field, 'Must not be empty');
    }
  }
}


/// One student's selected status in a class attendance register.
class AttendanceEntryInput {
  const AttendanceEntryInput({
    required this.studentId,
    required this.status,
    this.reason,
  });

  final String studentId;
  final AttendanceStatus status;
  final String? reason;
}

class AttendanceBatchResult {
  const AttendanceBatchResult({
    required this.saved,
    required this.alreadyRecorded,
  });

  final int saved;
  final int alreadyRecorded;
}
