import 'dart:convert';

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
        where: 'school_id = ? AND student_id = ? AND attendance_date = ?',
        whereArgs: [schoolId, studentId, date],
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
          where: 'school_id = ? AND student_id = ? AND attendance_date = ?',
          whereArgs: [schoolId, studentId, date],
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

  /// Returns only students already cached for this school and class.
  /// The cache must be populated from an authorized school data response.
  Future<List<AttendanceStudentSummary>> studentsForClass({
    required String schoolId,
    required String classId,
  }) async {
    _requireText(schoolId, 'schoolId');
    _requireText(classId, 'classId');
    final db = await _localDatabase.database;
    final rows = await db.query(
      'cached_students',
      where: "school_id = ? AND class_id = ? AND student_status = 'active'",
      whereArgs: [schoolId, classId],
      orderBy: 'display_name COLLATE NOCASE ASC',
    );
    return rows.map(AttendanceStudentSummary.fromMap).toList(growable: false);
  }

  /// Loads saved attendance for a class/date in a stable display order.
  Future<List<AttendanceDraftRecord>> attendanceForDate({
    required String schoolId,
    required String actorUserId,
    required String classId,
    required DateTime attendanceDate,
  }) async {
    final rows = await draftsForDate(
      schoolId: schoolId,
      actorUserId: actorUserId,
      classId: classId,
      attendanceDate: attendanceDate,
    );
    return rows.map(AttendanceDraftRecord.fromMap).toList(growable: false);
  }

  /// Edits only a record that is still pending on this device.
  /// Synced/failed/conflicted records require a server-authorized correction flow.
  Future<bool> updatePendingDraft({
    required String schoolId,
    required String actorUserId,
    required String attendanceId,
    required AttendanceStatus status,
    String? reason,
  }) async {
    _requireText(schoolId, 'schoolId');
    _requireText(actorUserId, 'actorUserId');
    _requireText(attendanceId, 'attendanceId');
    final db = await _localDatabase.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final cleanReason = reason?.trim();
    final normalizedReason =
        cleanReason == null || cleanReason.isEmpty ? null : cleanReason;

    return db.transaction((txn) async {
      final rows = await txn.query(
        'attendance_drafts',
        where: 'id = ? AND school_id = ? AND sync_state = ?',
        whereArgs: [attendanceId, schoolId, 'pending'],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final draft = rows.first;
      final operationId = draft['operation_id'] as String;
      final outboxRows = await txn.query(
        'sync_outbox',
        where: 'operation_id = ? AND school_id = ? AND actor_user_id = ? AND sync_state = ?',
        whereArgs: [operationId, schoolId, actorUserId, 'pending'],
        limit: 1,
      );
      if (outboxRows.isEmpty) return false;

      final payload = <String, Object?>{
        'attendance_id': attendanceId,
        'school_id': schoolId,
        'student_id': draft['student_id'],
        'class_id': draft['class_id'],
        'attendance_date': draft['attendance_date'],
        'status': status.value,
        'reason': normalizedReason,
        'created_at_device': draft['created_at'],
        'updated_at_device': now,
      };
      await txn.update(
        'attendance_drafts',
        {
          'status': status.value,
          'reason': normalizedReason,
          'updated_at': now,
        },
        where: 'id = ? AND school_id = ? AND sync_state = ?',
        whereArgs: [attendanceId, schoolId, 'pending'],
      );
      await txn.update(
        'sync_outbox',
        {'payload_json': jsonEncode(payload)},
        where: 'operation_id = ? AND school_id = ? AND actor_user_id = ? AND sync_state = ?',
        whereArgs: [operationId, schoolId, actorUserId, 'pending'],
      );
      return true;
    });
  }

  Future<List<Map<String, Object?>>> draftsForDate({
    required String schoolId,
    required String actorUserId,
    required String classId,
    required DateTime attendanceDate,
  }) async {
    _requireText(schoolId, 'schoolId');
    _requireText(actorUserId, 'actorUserId');
    _requireText(classId, 'classId');
    final db = await _localDatabase.database;
    return db.rawQuery(
      '''SELECT a.*
         FROM attendance_drafts a
         INNER JOIN sync_outbox o
           ON o.operation_id = a.operation_id
          AND o.school_id = a.school_id
        WHERE a.school_id = ?
          AND o.actor_user_id = ?
          AND a.class_id = ?
          AND a.attendance_date = ?
        ORDER BY a.created_at ASC''',
      [schoolId, actorUserId, classId, _dateOnly(attendanceDate)],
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


class AttendanceDraftRecord {
  const AttendanceDraftRecord({
    required this.id,
    required this.studentId,
    required this.status,
    required this.attendanceDate,
    required this.syncState,
    this.reason,
    this.serverRecordId,
  });

  final String id;
  final String studentId;
  final AttendanceStatus status;
  final String attendanceDate;
  final String syncState;
  final String? reason;
  final String? serverRecordId;

  bool get canEditLocally => syncState == 'pending';

  factory AttendanceDraftRecord.fromMap(Map<String, Object?> map) {
    final rawStatus = map['status'] as String;
    final status = AttendanceStatus.values.firstWhere(
      (value) => value.value == rawStatus,
      orElse: () => throw FormatException('Unknown attendance status: $rawStatus'),
    );
    return AttendanceDraftRecord(
      id: map['id'] as String,
      studentId: map['student_id'] as String,
      status: status,
      attendanceDate: map['attendance_date'] as String,
      syncState: map['sync_state'] as String,
      reason: map['reason'] as String?,
      serverRecordId: map['server_record_id'] as String?,
    );
  }
}


class AttendanceStudentSummary {
  const AttendanceStudentSummary({
    required this.id,
    required this.displayName,
    required this.admissionNumber,
  });

  final String id;
  final String displayName;
  final String admissionNumber;

  factory AttendanceStudentSummary.fromMap(Map<String, Object?> map) {
    return AttendanceStudentSummary(
      id: map['id'] as String,
      displayName: map['display_name'] as String,
      admissionNumber: map['admission_number'] as String,
    );
  }
}
