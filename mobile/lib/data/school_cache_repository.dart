import 'local_database.dart';

/// A school class/stream supplied by an authenticated, server-authorized API.
class SchoolClassRecord {
  const SchoolClassRecord({
    required this.id,
    required this.schoolId,
    required this.name,
    required this.updatedAt,
    this.level,
    this.streamName,
    this.academicYearId,
    this.isActive = true,
  });

  final String id;
  final String schoolId;
  final String name;
  final String updatedAt;
  final String? level;
  final String? streamName;
  final String? academicYearId;
  final bool isActive;

  factory SchoolClassRecord.fromMap(Map<String, Object?> map) {
    return SchoolClassRecord(
      id: map['id'] as String,
      schoolId: map['school_id'] as String,
      name: map['name'] as String,
      level: map['level'] as String?,
      streamName: map['stream_name'] as String?,
      academicYearId: map['academic_year_id'] as String?,
      isActive: (map['is_active'] as int? ?? 1) == 1,
      updatedAt: map['updated_at'] as String,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'school_id': schoolId,
        'name': name,
        'level': level,
        'stream_name': streamName,
        'academic_year_id': academicYearId,
        'is_active': isActive ? 1 : 0,
        'updated_at': updatedAt,
      };
}

/// A student record returned inside the caller's authorized school scope.
class CachedStudentRecord {
  const CachedStudentRecord({
    required this.id,
    required this.schoolId,
    required this.admissionNumber,
    required this.displayName,
    required this.updatedAt,
    this.classId,
    this.studentStatus = 'active',
  });

  final String id;
  final String schoolId;
  final String admissionNumber;
  final String displayName;
  final String updatedAt;
  final String? classId;
  final String studentStatus;

  factory CachedStudentRecord.fromMap(Map<String, Object?> map) {
    return CachedStudentRecord(
      id: map['id'] as String,
      schoolId: map['school_id'] as String,
      admissionNumber: map['admission_number'] as String,
      displayName: map['display_name'] as String,
      classId: map['class_id'] as String?,
      studentStatus: map['student_status'] as String? ?? 'active',
      updatedAt: map['updated_at'] as String,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'school_id': schoolId,
        'admission_number': admissionNumber,
        'display_name': displayName,
        'class_id': classId,
        'student_status': studentStatus,
        'updated_at': updatedAt,
      };
}

/// Local cache access for school classes and student records.
///
/// IMPORTANT: this is not an authentication boundary. Only call
/// [replaceAuthorizedSnapshot] after the server has authenticated the user
/// and filtered the response to the user's current school permissions.
class SchoolCacheRepository {
  SchoolCacheRepository({LocalDatabase? localDatabase})
      : _localDatabase = localDatabase ?? LocalDatabase.instance;

  final LocalDatabase _localDatabase;

  /// Replaces one school's cached roster in one transaction.
  ///
  /// Other schools' cache is untouched. Validation happens before any data is
  /// deleted, so malformed responses cannot partially erase a school's cache.
  Future<void> replaceAuthorizedSnapshot({
    required String schoolId,
    required List<SchoolClassRecord> classes,
    required List<CachedStudentRecord> students,
  }) async {
    _requireText(schoolId, 'schoolId');

    final classIds = <String>{};
    for (final schoolClass in classes) {
      if (schoolClass.schoolId != schoolId) {
        throw ArgumentError('A class belongs to a different school');
      }
      _requireText(schoolClass.id, 'class.id');
      _requireText(schoolClass.name, 'class.name');
      if (!classIds.add(schoolClass.id)) {
        throw ArgumentError('Duplicate class ID: ${schoolClass.id}');
      }
    }

    final studentIds = <String>{};
    final admissionNumbers = <String>{};
    for (final student in students) {
      if (student.schoolId != schoolId) {
        throw ArgumentError('A student belongs to a different school');
      }
      _requireText(student.id, 'student.id');
      _requireText(student.admissionNumber, 'student.admissionNumber');
      _requireText(student.displayName, 'student.displayName');
      if (!studentIds.add(student.id)) {
        throw ArgumentError('Duplicate student ID: ${student.id}');
      }
      if (!admissionNumbers.add(student.admissionNumber)) {
        throw ArgumentError(
          'Duplicate admission number: ${student.admissionNumber}',
        );
      }
      if (student.classId != null && !classIds.contains(student.classId)) {
        throw ArgumentError(
          'Student ${student.id} refers to a class outside this snapshot',
        );
      }
    }

    final db = await _localDatabase.database;
    await db.transaction((txn) async {
      await txn.delete(
        'cached_students',
        where: 'school_id = ?',
        whereArgs: [schoolId],
      );
      await txn.delete(
        'cached_classes',
        where: 'school_id = ?',
        whereArgs: [schoolId],
      );

      for (final schoolClass in classes) {
        await txn.insert('cached_classes', schoolClass.toMap());
      }
      for (final student in students) {
        await txn.insert('cached_students', student.toMap());
      }
    });
  }

  Future<List<SchoolClassRecord>> classesForSchool({
    required String schoolId,
    bool activeOnly = true,
  }) async {
    _requireText(schoolId, 'schoolId');
    final db = await _localDatabase.database;
    final rows = await db.query(
      'cached_classes',
      where: activeOnly ? 'school_id = ? AND is_active = 1' : 'school_id = ?',
      whereArgs: [schoolId],
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(SchoolClassRecord.fromMap).toList(growable: false);
  }

  Future<List<CachedStudentRecord>> studentsForSchool({
    required String schoolId,
    String? classId,
    bool activeOnly = true,
  }) async {
    _requireText(schoolId, 'schoolId');
    final clauses = <String>['school_id = ?'];
    final args = <Object?>[schoolId];
    if (classId != null) {
      _requireText(classId, 'classId');
      clauses.add('class_id = ?');
      args.add(classId);
    }
    if (activeOnly) clauses.add("student_status = 'active'");
    final db = await _localDatabase.database;
    final rows = await db.query(
      'cached_students',
      where: clauses.join(' AND '),
      whereArgs: args,
      orderBy: 'display_name COLLATE NOCASE ASC',
    );
    return rows.map(CachedStudentRecord.fromMap).toList(growable: false);
  }

  static void _requireText(String value, String field) {
    if (value.trim().isEmpty) {
      throw ArgumentError.value(value, field, 'Must not be empty');
    }
  }
}
