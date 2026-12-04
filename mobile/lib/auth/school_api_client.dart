import 'dart:convert';

import 'package:http/http.dart' as http;

import 'account_models.dart';
import '../data/school_cache_repository.dart';

typedef SchoolAccessTokenProvider = Future<String> Function();

class GuardianLinkedChild {
  const GuardianLinkedChild({
    required this.studentId,
    required this.studentName,
    required this.admissionNumber,
  });

  final String studentId;
  final String studentName;
  final String admissionNumber;
}

class SchoolApiException implements Exception {
  const SchoolApiException(this.code, this.message, {this.statusCode});

  final String code;
  final String message;
  final int? statusCode;

  @override
  String toString() => 'SchoolApiException($code): $message';
}

/// Small authenticated client for trusted school API calls.
///
/// It never stores tokens. The caller supplies a short-lived token from the
/// selected identity provider's secure session storage.
class SchoolApiClient {
  SchoolApiClient({
    required this.baseUri,
    required this.accessTokenProvider,
    http.Client? client,
  }) : _client = client ?? http.Client() {
    if (baseUri.scheme != 'https') {
      throw ArgumentError.value(baseUri, 'baseUri', 'School API must use HTTPS.');
    }
  }

  final Uri baseUri;
  final SchoolAccessTokenProvider accessTokenProvider;
  final http.Client _client;

  Future<AccountContext> fetchAccountContext() async {
    final token = (await accessTokenProvider()).trim();
    if (token.isEmpty) {
      throw const SchoolApiException(
        'authentication_required',
        'Sign in again to continue.',
      );
    }

    final response = await _client.get(
      baseUri.resolve('/v1/me'),
      headers: {
        'authorization': 'Bearer $token',
        'accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 20));

    if (response.statusCode != 200) {
      var code = 'school_api_error';
      try {
        final body = jsonDecode(response.body);
        if (body is Map && body['code'] is String) {
          code = body['code'] as String;
        }
      } catch (_) {
        // Do not expose raw server response text.
      }
      throw SchoolApiException(
        code,
        response.statusCode == 401
            ? 'Your session has expired. Sign in again.'
            : 'The school account could not be loaded.',
        statusCode: response.statusCode,
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) throw const FormatException();
      return AccountContext.fromApiJson(
        decoded.map((key, value) => MapEntry(key.toString(), value)),
      );
    } catch (_) {
      throw const SchoolApiException(
        'invalid_account_response',
        'The school account response was incomplete or invalid.',
      );
    }
  }


  /// Returns the minimal school membership directory. The API enforces
  /// school-administrator access; the client does not cache this sensitive list.
  Future<List<Map<String, Object?>>> fetchSchoolMembers(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/members',
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_school_members_response',
        'The school member list could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final record = item.map((key, value) => MapEntry(key.toString(), value));
        if (record['id'] is! String ||
            record['displayName'] is! String ||
            record['role'] is! String ||
            !const ['active', 'suspended', 'revoked'].contains(record['status']) ||
            record['accountActive'] is! bool) {
          throw const FormatException();
        }
        return record;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_school_members_response',
        'The school member list contained an invalid record.',
      );
    }
  }

  Future<Map<String, Object?>> updateSchoolMemberStatus({
    required String schoolId,
    required String memberUserId,
    required String status,
  }) {
    _requireSchoolId(schoolId);
    if (memberUserId.length != 36) {
      throw ArgumentError.value(memberUserId, 'memberUserId');
    }
    if (status != 'suspended' && status != 'revoked') {
      throw ArgumentError.value(status, 'status', 'Must be suspended or revoked.');
    }
    return _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/members/${Uri.encodeComponent(memberUserId)}',
      {'status': status},
    );
  }

  Future<List<Map<String, Object?>>> fetchSchoolTeachers(String schoolId) =>
      _fetchSchoolItems('/v1/schools/${Uri.encodeComponent(schoolId)}/teachers');

  Future<List<Map<String, Object?>>> fetchSchoolStaff(String schoolId) =>
      _fetchSchoolItems('/v1/schools/${Uri.encodeComponent(schoolId)}/staff');

  Future<Map<String, Object?>> updateSchoolStaffEmploymentStatus({
    required String schoolId,
    required String staffUserId,
    required String status,
  }) {
    _requireSchoolId(schoolId);
    if (staffUserId.length != 36) {
      throw ArgumentError.value(staffUserId, 'staffUserId');
    }
    if (status != 'active' && status != 'suspended' && status != 'left') {
      throw ArgumentError.value(
        status,
        'status',
        'Must be active, suspended or left.',
      );
    }
    return _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/staff/${Uri.encodeComponent(staffUserId)}/employment-status',
      {'status': status},
    );
  }

  Future<List<Map<String, Object?>>> fetchTeachingAssignments(String schoolId) =>
      _fetchSchoolItems('/v1/schools/${Uri.encodeComponent(schoolId)}/teaching-assignments');

  Future<Map<String, Object?>> createTeachingAssignment({
    required String schoolId,
    required String staffUserId,
    required String classId,
    required String subjectId,
    required String academicYearId,
  }) =>
      _postJson(
        '/v1/schools/${Uri.encodeComponent(schoolId)}/teaching-assignments',
        {
          'staffUserId': staffUserId,
          'classId': classId,
          'subjectId': subjectId,
          'academicYearId': academicYearId,
        },
      );

  Future<Map<String, Object?>> updateTeachingAssignmentStatus({
    required String schoolId,
    required String assignmentId,
    required String status,
  }) {
    if (status != 'active' && status != 'inactive') {
      throw ArgumentError.value(status, 'status', 'Must be active or inactive.');
    }
    return _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/teaching-assignments/${Uri.encodeComponent(assignmentId)}',
      {'status': status},
    );
  }

  Future<List<Map<String, Object?>>> fetchAcademicYears(
    String schoolId, {
    bool includeArchived = false,
  }) => _fetchSchoolItems(
        '/v1/schools/${Uri.encodeComponent(schoolId)}/academic-years${includeArchived ? '?includeArchived=true' : ''}',
      );

  Future<List<Map<String, Object?>>> fetchSchoolTerms(
    String schoolId, {
    String? academicYearId,
    bool includeArchived = false,
  }) {
    final parameters = <String, String>{
      if (academicYearId != null) 'academicYearId': academicYearId,
      if (includeArchived) 'includeArchived': 'true',
    };
    final query = parameters.isEmpty ? '' : '?'
        + parameters.entries.map((entry) =>
            '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}').join('&');
    return _fetchSchoolItems(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/terms$query',
    );
  }

  Future<List<Map<String, Object?>>> fetchSchoolSubjects(
    String schoolId, {
    bool includeArchived = false,
  }) => _fetchSchoolItems(
        '/v1/schools/${Uri.encodeComponent(schoolId)}/subjects${includeArchived ? '?includeArchived=true' : ''}',
      );

  Future<List<Map<String, Object?>>> _fetchSchoolItems(String path) async {
    final body = await _getJson(path);
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_academic_setup_response',
        'The academic setup list could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        return item.map((key, value) => MapEntry(key.toString(), value));
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_academic_setup_response',
        'The academic setup list contained an invalid record.',
      );
    }
  }

  Future<Map<String, Object?>> createAcademicYear({
    required String schoolId,
    required String name,
    required String startDate,
    required String endDate,
    String status = 'planned',
  }) =>
      _postJson(
        '/v1/schools/${Uri.encodeComponent(schoolId)}/academic-years',
        {
          'name': name,
          'startDate': startDate,
          'endDate': endDate,
          'status': status,
        },
      );

  Future<Map<String, Object?>> createSchoolTerm({
    required String schoolId,
    required String academicYearId,
    required String name,
    required String startDate,
    required String endDate,
  }) =>
      _postJson(
        '/v1/schools/${Uri.encodeComponent(schoolId)}/terms',
        {
          'academicYearId': academicYearId,
          'name': name,
          'startDate': startDate,
          'endDate': endDate,
        },
      );

  Future<Map<String, Object?>> createSchoolClass({
    required String schoolId,
    required String academicYearId,
    required String name,
    String streamName = '',
  }) =>
      _postJson(
        '/v1/schools/${Uri.encodeComponent(schoolId)}/classes',
        {
          'academicYearId': academicYearId,
          'name': name,
          'streamName': streamName,
        },
      );

  Future<Map<String, Object?>> setAcademicRecordArchived({
    required String schoolId,
    required String recordType,
    required String recordId,
    required bool archived,
  }) {
    const allowed = {'academic-years', 'terms', 'classes', 'subjects'};
    if (!allowed.contains(recordType)) {
      throw ArgumentError.value(recordType, 'recordType', 'Unsupported academic record type.');
    }
    return _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/academic-records/$recordType/${Uri.encodeComponent(recordId)}',
      {'archived': archived},
    );
  }

  Future<Map<String, Object?>> createSchoolSubject({
    required String schoolId,
    required String name,
    required String code,
  }) =>
      _postJson(
        '/v1/schools/${Uri.encodeComponent(schoolId)}/subjects',
        {'name': name, 'code': code},
      );

  Future<List<SchoolClassRecord>> fetchSchoolClasses(
    String schoolId, {
    bool includeArchived = false,
  }) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/classes${includeArchived ? '?includeArchived=true' : ''}',
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_classes_response',
        'The school class list could not be understood.',
      );
    }
    final fetchedAt = DateTime.now().toUtc().toIso8601String();
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        return SchoolClassRecord(
          id: item['id'] as String,
          schoolId: item['schoolId'] as String,
          name: item['name'] as String,
          streamName: item['streamName'] as String?,
          isActive: item['isActive'] as bool? ?? true,
          updatedAt: fetchedAt,
        );
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_classes_response',
        'The school class list contained an invalid record.',
      );
    }
  }

  /// Registers a student. The API permits this action only for school administrators.
  Future<Map<String, Object?>> createSchoolStudent({
    required String schoolId,
    required String admissionNumber,
    required String displayName,
    String? classId,
    String? operationId,
  }) async {
    _requireSchoolId(schoolId);
    if (admissionNumber.trim().isEmpty ||
        admissionNumber.trim().length > 40 ||
        displayName.trim().isEmpty ||
        displayName.trim().length > 160 ||
        (classId != null && classId.trim().isEmpty)) {
      throw ArgumentError('Check the admission number, learner name and optional class.');
    }
    if (operationId != null &&
        !RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}
    for (final key in ['id', 'schoolId', 'admissionNumber', 'displayName', 'studentStatus']) {
      if (body[key] is! String) {
        throw const SchoolApiException(
          'invalid_student_admission_response',
          'The student admission response could not be understood.',
        );
      }
    }
    if (body['schoolId'] != schoolId ||
        body['admissionNumber'] != admissionNumber.trim() ||
        body['displayName'] != displayName.trim()) {
      throw const SchoolApiException(
        'invalid_student_admission_response',
        'The student admission response did not match the submitted record.',
      );
    }
    return body;
  }

  Future<SchoolStudentPage> fetchStudentsPage({
    required String schoolId,
    String? classId,
    String? cursor,
    int limit = 100,
  }) async {
    _requireSchoolId(schoolId);
    if (classId != null && classId.trim().isEmpty) {
      throw ArgumentError.value(classId, 'classId');
    }
    if (cursor != null && cursor.trim().isEmpty) {
      throw ArgumentError.value(cursor, 'cursor');
    }
    if (limit < 1 || limit > 100) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 100.');
    }
    final query = <String, String>{'limit': '$limit'};
    if (classId != null) query['classId'] = classId;
    if (cursor != null) query['cursor'] = cursor;
    final path = '/v1/schools/${Uri.encodeComponent(schoolId)}/students';
    final body = await _getJson(path, query: query);
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_students_response',
        'The student list could not be understood.',
      );
    }
    final fetchedAt = DateTime.now().toUtc().toIso8601String();
    try {
      final students = items.map((item) {
        if (item is! Map) throw const FormatException();
        return CachedStudentRecord(
          id: item['id'] as String,
          schoolId: item['schoolId'] as String,
          admissionNumber: item['admissionNumber'] as String,
          displayName: item['displayName'] as String,
          classId: item['classId'] as String?,
          studentStatus: item['studentStatus'] as String? ?? 'active',
          updatedAt: fetchedAt,
        );
      }).toList(growable: false);
      final nextCursor = body['nextCursor'];
      if (nextCursor != null && nextCursor is! String) {
        throw const FormatException();
      }
      return SchoolStudentPage(
        students: students,
        nextCursor: nextCursor as String?,
      );
    } catch (_) {
      throw const SchoolApiException(
        'invalid_students_response',
        'The student list contained an invalid record.',
      );
    }
  }

  /// Loads school-authorized choices for the marks-entry form.
  Future<Map<String, List<Map<String, Object?>>>> fetchResultEntryOptions(
    String schoolId, {
    String? classId,
  }) async {
    _requireSchoolId(schoolId);
    final query = <String, String>{};
    if (classId != null) query['classId'] = classId;
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/results/options',
      query: query,
    );
    Map<String, List<Map<String, Object?>>> parseList(String key) {
      final raw = body[key];
      if (raw is! List) throw const FormatException();
      return {
        key: raw.map((item) {
          if (item is! Map) throw const FormatException();
          return item.map((k, v) => MapEntry(k.toString(), v));
        }).toList(growable: false),
      };
    }
    try {
      return {
        ...parseList('classes'),
        ...parseList('students'),
        ...parseList('subjects'),
        ...parseList('terms'),
      };
    } catch (_) {
      throw const SchoolApiException(
        'invalid_result_entry_options',
        'The classes, students, subjects or terms could not be loaded.',
      );
    }
  }

  /// Enters a draft or publishes a result; the server enforces school and assignment access.
  Future<Map<String, Object?>> createStudentResult({
    required String schoolId,
    required String studentId,
    required String classId,
    required String subjectId,
    required String termId,
    required String assessmentName,
    required double score,
    required double maximumScore,
    String teacherComment = '',
    bool publish = false,
    String? operationId,
  }) async {
    _requireSchoolId(schoolId);
    if ([studentId, classId, subjectId, termId].any((value) => value.trim().isEmpty) ||
        assessmentName.trim().isEmpty ||
        !score.isFinite || !maximumScore.isFinite ||
        score < 0 || maximumScore <= 0 || score > maximumScore ||
        teacherComment.length > 2000 ||
        (operationId != null && operationId.trim().isEmpty)) {
      throw ArgumentError('Check the result details and score.');
    }
    final body = await _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/results',
      {
        'studentId': studentId,
        'classId': classId,
        'subjectId': subjectId,
        'termId': termId,
        'assessmentName': assessmentName.trim(),
        'score': score,
        'maximumScore': maximumScore,
        'teacherComment': teacherComment.trim(),
        'status': publish ? 'published' : 'draft',
        if (operationId != null) 'operationId': operationId,
      },
    );
    if (body['id'] is! String || body['status'] != (publish ? 'published' : 'draft')) {
      throw const SchoolApiException(
        'invalid_result_response',
        'The saved result response could not be understood.',
      );
    }
    return body;
  }

  /// Updates an existing draft. The server and database reject published rows
  /// and drafts not owned by this signed-in staff member.
  Future<Map<String, Object?>> updateStudentResult({
    required String schoolId,
    required String resultId,
    required String assessmentName,
    required double score,
    required double maximumScore,
    String teacherComment = '',
    bool publish = false,
  }) async {
    _requireSchoolId(schoolId);
    if (resultId.trim().isEmpty || assessmentName.trim().isEmpty ||
        !score.isFinite || !maximumScore.isFinite ||
        score < 0 || maximumScore <= 0 || score > maximumScore ||
        teacherComment.length > 2000) {
      throw ArgumentError('Check the result details and score.');
    }
    final body = await _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/results/${Uri.encodeComponent(resultId)}',
      {
        'assessmentName': assessmentName.trim(),
        'score': score,
        'maximumScore': maximumScore,
        'teacherComment': teacherComment.trim(),
        'status': publish ? 'published' : 'draft',
      },
    );
    if (body['id'] != resultId || body['status'] != (publish ? 'published' : 'draft')) {
      throw const SchoolApiException(
        'invalid_result_update_response',
        'The updated result response could not be understood.',
      );
    }
    return body;
  }

  /// Returns results visible to an administrator or assigned teacher in this school.
  Future<List<Map<String, Object?>>> fetchSchoolResults(
    String schoolId, {
    String? termId,
  }) async {
    _requireSchoolId(schoolId);
    if (termId != null && termId.trim().isEmpty) {
      throw ArgumentError.value(termId, 'termId');
    }
    final query = <String, String>{};
    if (termId != null) query['termId'] = termId;
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/results',
      query: query.isEmpty ? null : query,
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException('invalid_school_results_response', 'The school results list could not be understood.');
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['id', 'studentId', 'studentName', 'subjectName', 'termName', 'assessmentName', 'score', 'maximumScore', 'status', 'recordedBy']) {
          if (row[key] == null) throw const FormatException();
        }
        if (!['draft', 'published'].contains(row['status']) || row['score'] is! String || row['maximumScore'] is! String || row['recordedBy'] is! String) {
          throw const FormatException();
        }
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException('invalid_school_results_response', 'The school results list contained an invalid record.');
    }
  }

  /// Returns published results visible to the signed-in guardian for one verified child.
  Future<List<Map<String, Object?>>> fetchGuardianResults(
    String schoolId, {
    required String studentId,
    String? termId,
  }) async {
    _requireSchoolId(schoolId);
    if (studentId.trim().isEmpty || (termId != null && termId.trim().isEmpty)) {
      throw ArgumentError('Student and optional term identifiers must not be empty.');
    }
    final query = <String, String>{'studentId': studentId};
    if (termId != null) query['termId'] = termId;
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/results',
      query: query,
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_results_response',
        'The results list could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in [
          'id', 'studentId', 'subjectName', 'termName',
          'assessmentName', 'score', 'maximumScore', 'status',
        ]) {
          if (row[key] == null) throw const FormatException();
        }
        if (row['studentId'] != studentId || row['status'] != 'published') {
          throw const FormatException();
        }
        if (row['score'] is! String || row['maximumScore'] is! String) {
          throw const FormatException();
        }
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_results_response',
        'The results list contained an invalid or unpublished record.',
      );
    }
  }

  /// Returns the recent attendance history RLS exposes to this guardian.
  Future<List<Map<String, Object?>>> fetchGuardianAttendance(
    String schoolId, {
    String? studentId,
  }) async {
    _requireSchoolId(schoolId);
    if (studentId != null && studentId.trim().isEmpty) {
      throw ArgumentError.value(studentId, 'studentId');
    }
    final query = <String, String>{};
    if (studentId != null) query['studentId'] = studentId;
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/attendance',
      query: query.isEmpty ? null : query,
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_attendance_response',
        'The attendance history could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['id', 'studentId', 'classId', 'attendanceDate', 'status']) {
          if (row[key] is! String) throw const FormatException();
        }
        if (!['present', 'absent', 'late', 'excused'].contains(row['status'])) {
          throw const FormatException();
        }
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_attendance_response',
        'The attendance history contained an invalid record.',
      );
    }
  }

  Future<Map<String, Object?>> createGuardianLink({
    required String schoolId,
    required String guardianUserId,
    required String studentId,
  }) async {
    _requireSchoolId(schoolId);
    return _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/links',
      {'guardianUserId': guardianUserId, 'studentId': studentId},
    );
  }

  Future<Map<String, Object?>> decideGuardianLink({
    required String schoolId,
    required String linkId,
    required String decision,
  }) async {
    _requireSchoolId(schoolId);
    if (decision != 'verified' && decision != 'rejected') {
      throw ArgumentError.value(decision, 'decision');
    }
    return _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/links/${Uri.encodeComponent(linkId)}',
      {'decision': decision},
    );
  }

  /// Submits a child-link request without revealing whether the learner exists.
  Future<Map<String, Object?>> createGuardianLinkRequest({
    required String schoolId,
    required String admissionNumber,
    required String learnerName,
  }) async {
    _requireSchoolId(schoolId);
    final admission = admissionNumber.trim();
    final name = learnerName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (admission.isEmpty || admission.length > 64 ||
        name.isEmpty || name.length > 160) {
      throw ArgumentError('Enter the admission number and learner full name.');
    }
    return _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/link-requests',
      {'admissionNumber': admission, 'learnerName': name},
    );
  }

  /// Loads only this guardian's own request statuses, or the admin pending queue.
  Future<List<Map<String, Object?>>> fetchGuardianLinkRequests(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/link-requests',
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_link_requests_response',
        'Your child-link requests could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['requestId', 'admissionNumber', 'learnerName', 'status']) {
          if (row[key] is! String) throw const FormatException();
        }
        if (!['pending', 'verified', 'rejected', 'expired'].contains(row['status'])) {
          throw const FormatException();
        }
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_link_requests_response',
        'Your child-link request list contained an invalid record.',
      );
    }
  }

  Future<Map<String, Object?>> decideGuardianLinkRequest({
    required String schoolId,
    required String requestId,
    required String decision,
  }) async {
    _requireSchoolId(schoolId);
    if (requestId.trim().isEmpty ||
        (decision != 'verified' && decision != 'rejected')) {
      throw ArgumentError('Choose a valid child-link request decision.');
    }
    return _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/link-requests/${Uri.encodeComponent(requestId)}',
      {'decision': decision},
    );
  }

  /// Returns active guardian accounts available for linking in this school.
  Future<List<Map<String, Object?>>> fetchGuardianDirectory(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/directory',
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_directory_response',
        'The guardian directory could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        if (row['id'] is! String || row['displayName'] is! String) {
          throw const FormatException();
        }
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_directory_response',
        'The guardian directory contained an invalid record.',
      );
    }
  }

  /// Returns pending guardian-link requests for school-administrator review.
  Future<List<Map<String, Object?>>> fetchPendingGuardianLinks(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/links',
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_links_response',
        'The pending guardian requests could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['linkId', 'guardianUserId', 'studentId', 'status']) {
          if (row[key] is! String) throw const FormatException();
        }
        if (row['status'] != 'pending') throw const FormatException();
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_links_response',
        'The pending guardian requests contained an invalid record.',
      );
    }
  }

  /// Returns only school-verified child links for the authenticated guardian.
  Future<List<GuardianLinkedChild>> fetchGuardianChildren(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/children',
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_children_response',
        'The linked-child list could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        return GuardianLinkedChild(
          studentId: item['studentId'] as String,
          studentName: item['studentName'] as String,
          admissionNumber: item['admissionNumber'] as String,
        );
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_children_response',
        'The linked-child list contained an invalid record.',
      );
    }
  }

  /// Issues a fee invoice. The server derives the school and creator from the authenticated session.
  Future<Map<String, Object?>> createFeeInvoice({
    required String schoolId,
    required String studentId,
    required String academicYearId,
    required String termId,
    required String description,
    required int amountDuePesewas,
    String? dueDate,
  }) async {
    _requireSchoolId(schoolId);
    for (final entry in {
      'studentId': studentId,
      'academicYearId': academicYearId,
      'termId': termId,
    }.entries) {
      if (entry.value.trim().isEmpty) {
        throw ArgumentError.value(entry.value, entry.key, 'Must not be empty.');
      }
    }
    final normalizedDescription = description.trim();
    if (normalizedDescription.isEmpty || normalizedDescription.length > 240) {
      throw ArgumentError.value(description, 'description', 'Must be 1–240 characters.');
    }
    if (amountDuePesewas < 1 || amountDuePesewas > 9007199254740991) {
      throw ArgumentError.value(amountDuePesewas, 'amountDuePesewas', 'Must be a positive safe integer of pesewas.');
    }
    if (dueDate != null) {
      final parsedDate = DateTime.tryParse(dueDate);
      if (parsedDate == null || parsedDate.toIso8601String().substring(0, 10) != dueDate) {
        throw ArgumentError.value(dueDate, 'dueDate', 'Must be a real YYYY-MM-DD date.');
      }
    }

    final body = await _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/fees/invoices',
      {
        'studentId': studentId,
        'academicYearId': academicYearId,
        'termId': termId,
        'description': normalizedDescription,
        'amountDuePesewas': amountDuePesewas,
        'dueDate': dueDate,
      },
    );
    if (body['invoiceId'] is! String ||
        body['invoiceNumber'] is! String ||
        body['status'] != 'issued') {
      throw const SchoolApiException(
        'invalid_fee_invoice_response',
        'The school server did not confirm that the invoice was issued.',
      );
    }
    return body;
  }

  Future<List<Map<String, Object?>>> fetchFeeInvoices(String schoolId, {String? studentId}) async {
    _requireSchoolId(schoolId);
    if (studentId != null && studentId.trim().isEmpty) {
      throw ArgumentError.value(studentId, 'studentId');
    }
    final query = <String, String>{};
    if (studentId != null) query['studentId'] = studentId;
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/fees/invoices',
      query: query.isEmpty ? null : query,
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_fee_invoices_response',
        'The school fee invoice list could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final invoice = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['invoiceId', 'studentId', 'invoiceNumber', 'description', 'amountDuePesewas', 'amountPaidPesewas', 'balancePesewas', 'currency', 'status']) {
          if (invoice[key] == null) throw const FormatException();
        }
        if (invoice['dueDate'] != null && invoice['dueDate'] is! String) {
          throw const FormatException();
        }
        return invoice;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_fee_invoices_response',
        'The school fee invoice list contained an invalid record.',
      );
    }
  }


  /// Fetches the authenticated administrator's school-wide manual payment ledger.
  Future<Map<String, Object?>> fetchFeePayments(
    String schoolId, {
    String? cursor,
    int limit = 50,
  }) async {
    _requireSchoolId(schoolId);
    if (limit < 1 || limit > 100) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 100.');
    }
    if (cursor != null && cursor.trim().isEmpty) {
      throw ArgumentError.value(cursor, 'cursor');
    }
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/fees/payments',
      query: {
        'limit': limit.toString(),
        if (cursor != null) 'cursor': cursor,
      },
    );
    final rawItems = body['items'];
    final nextCursor = body['nextCursor'];
    if (rawItems is! List || (nextCursor != null && nextCursor is! String)) {
      throw const SchoolApiException(
        'invalid_fee_payments_response',
        'The school payment list could not be understood.',
      );
    }
    try {
      final items = rawItems.map((item) {
        if (item is! Map) throw const FormatException();
        final record = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in [
          'paymentId',
          'invoiceId',
          'invoiceNumber',
          'studentId',
          'studentName',
          'amountPaidPesewas',
          'paymentMethod',
          'receiptNumber',
          'serverCreatedAt',
        ]) {
          if (record[key] is! String) throw const FormatException();
        }
        if (record['isReversed'] is! bool) throw const FormatException();
        for (final key in ['referenceNote', 'reversalId', 'amountReversedPesewas', 'reversalReason', 'reversedAt']) {
          if (record[key] != null && record[key] is! String) {
            throw const FormatException();
          }
        }
        if (record['isReversed'] == true &&
            (record['reversalId'] == null ||
             record['amountReversedPesewas'] == null ||
             record['reversalReason'] == null ||
             record['reversedAt'] == null)) {
          throw const FormatException();
        }
        return record;
      }).toList(growable: false);
      return {
        'items': items,
        'nextCursor': nextCursor as String?,
      };
    } catch (_) {
      throw const SchoolApiException(
        'invalid_fee_payments_response',
        'The school payment list contained an invalid record.',
      );
    }
  }

  /// Performs a full ledger reversal. It does not trigger a refund or money transfer.
  Future<Map<String, Object?>> reverseFeePayment({
    required String schoolId,
    required String paymentId,
    required String operationId,
    required String reason,
  }) async {
    _requireSchoolId(schoolId);
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      caseSensitive: false,
    );
    if (!uuid.hasMatch(paymentId)) {
      throw ArgumentError.value(paymentId, 'paymentId', 'Must be a valid UUID.');
    }
    if (!uuid.hasMatch(operationId)) {
      throw ArgumentError.value(operationId, 'operationId', 'Must be a valid UUID.');
    }
    final normalizedReason = reason.trim();
    if (normalizedReason.length < 3 || normalizedReason.length > 500) {
      throw ArgumentError.value(reason, 'reason', 'Must be 3–500 characters.');
    }
    final path = '/v1/schools/' + Uri.encodeComponent(schoolId) +
        '/fees/payments/' + Uri.encodeComponent(paymentId) + '/reversals';
    final body = await _postJson(path, {
      'operationId': operationId,
      'reason': normalizedReason,
    });
    if (!const {'accepted', 'already_applied'}.contains(body['status']) ||
        body['reversalId'] is! String ||
        body['paymentId'] != paymentId ||
        body['invoiceId'] is! String ||
        body['receiptNumber'] is! String ||
        body['amountReversedPesewas'] is! int ||
        body['reason'] != normalizedReason) {
      throw const SchoolApiException(
        'invalid_fee_payment_reversal_response',
        'The server did not confirm the payment reversal.',
      );
    }
    return body;
  }

  Future<List<Map<String, Object?>>> fetchGuardianContactRequests(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson('/v1/schools/${Uri.encodeComponent(schoolId)}/contact-requests');
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException('invalid_contact_requests_response', 'The school contact request list could not be understood.');
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final record = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['requestId', 'subject', 'message', 'status', 'createdAt']) {
          if (record[key] == null) throw const FormatException();
        }
        return record;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException('invalid_contact_requests_response', 'The school contact request list contained an invalid record.');
    }
  }

  Future<Map<String, Object?>> createGuardianContactRequest({
    required String schoolId,
    required String subject,
    required String message,
    String? studentId,
  }) async {
    _requireSchoolId(schoolId);
    return _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/contact-requests',
      {
        'subject': subject,
        'message': message,
        if (studentId != null) 'studentId': studentId,
      },
    );
  }

  Future<Map<String, Object?>> replyToGuardianContactRequest({
    required String schoolId,
    required String requestId,
    required String staffReply,
    String status = 'responded',
  }) async {
    _requireSchoolId(schoolId);
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(requestId)) {
      throw const SchoolApiException(
        'invalid_contact_request_id',
        'The contact request ID is invalid.',
      );
    }
    return _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/contact-requests/${Uri.encodeComponent(requestId)}',
      {'staffReply': staffReply, 'status': status},
    );
  }

  /// Returns announcements visible under the signed-in member's RLS scope.
  Future<List<Map<String, Object?>>> fetchAnnouncements(String schoolId) =>
      _fetchCommunicationItems(

        schoolId,
        'announcements',
        requiredKeys: const ['id', 'title', 'body', 'publishedAt'],
      );

  /// Returns homework visible under the signed-in member's RLS scope.
  Future<List<Map<String, Object?>>> fetchHomework(String schoolId) =>
      _fetchCommunicationItems(
        schoolId,
        'homework',
        requiredKeys: const ['id', 'classId', 'title', 'instructions', 'publishedAt'],
      );

  Future<List<Map<String, Object?>>> _fetchCommunicationItems(
    String schoolId,
    String resource, {
    required List<String> requiredKeys,
  }) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/$resource',
    );
    final items = body['items'];
    if (items is! List) {
      throw SchoolApiException(
        'invalid_${resource}_response',
        'The school $resource list could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final record = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in requiredKeys) {
          if (record[key] == null) throw const FormatException();
        }
        return record;
      }).toList(growable: false);
    } catch (_) {
      throw SchoolApiException(
        'invalid_${resource}_response',
        'The school $resource list contained an invalid record.',
      );
    }
  }

  Future<Map<String, Object?>> publishAnnouncement({
    required String schoolId,
    required String title,
    required String body,
    String? classId,
  }) async {
    _requireSchoolId(schoolId);
    return _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/announcements',
      {
        'title': title,
        'body': body,
        if (classId != null) 'classId': classId,
      },
    );
  }

  Future<Map<String, Object?>> publishHomework({
    required String schoolId,
    required String classId,
    required String title,
    required String instructions,
    String? dueDate,
  }) async {
    _requireSchoolId(schoolId);
    return _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/homework',
      {
        'classId': classId,
        'title': title,
        'instructions': instructions,
        if (dueDate != null) 'dueDate': dueDate,
      },
    );
  }

  Future<Map<String, Object?>> _postJson(
    String path,
    Map<String, Object?> payload,
  ) async {
    final token = (await accessTokenProvider()).trim();
    if (token.isEmpty) {
      throw const SchoolApiException(
        'authentication_required',
        'Sign in again to continue.',
      );
    }
    final response = await _client.post(
      baseUri.resolve(path),
      headers: {
        'authorization': 'Bearer $token',
        'accept': 'application/json',
        'content-type': 'application/json',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(response.body);
    if (response.statusCode != 201 && response.statusCode != 200) {
      final code = decoded is Map && decoded['code'] is String
          ? decoded['code'] as String
          : 'school_api_error';
      throw SchoolApiException(
        code,
        response.statusCode == 401
            ? 'Your session has expired. Sign in again.'
            : 'The school record could not be published.',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map) {
      throw const SchoolApiException(
        'invalid_api_response',
        'The school server returned an invalid response.',
      );
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  Future<Map<String, Object?>> _patchJson(
    String path,
    Map<String, Object?> payload,
  ) async {
    final token = (await accessTokenProvider()).trim();
    if (token.isEmpty) {
      throw const SchoolApiException('authentication_required', 'Sign in again to continue.');
    }
    final response = await _client.patch(
      baseUri.resolve(path),
      headers: {
        'authorization': 'Bearer $token',
        'accept': 'application/json',
        'content-type': 'application/json',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(response.body);
    if (response.statusCode != 200) {
      final code = decoded is Map && decoded['code'] is String
          ? decoded['code'] as String
          : 'school_api_error';
      throw SchoolApiException(
        code,
        response.statusCode == 401
            ? 'Your session has expired. Sign in again.'
            : 'This draft could not be updated. It may have been published or your access may have changed.',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map) {
      throw const SchoolApiException('invalid_api_response', 'The school server returned an invalid response.');
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  Future<Map<String, Object?>> _getJson(
    String path, {
    Map<String, String>? query,
  }) async {
    final token = (await accessTokenProvider()).trim();
    if (token.isEmpty) {
      throw const SchoolApiException(
        'authentication_required',
        'Sign in again to continue.',
      );
    }
    final uri = baseUri.resolve(path).replace(queryParameters: query);
    final response = await _client.get(
      uri,
      headers: {
        'authorization': 'Bearer $token',
        'accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      var code = 'school_api_error';
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['code'] is String) {
          code = decoded['code'] as String;
        }
      } catch (_) {}
      throw SchoolApiException(
        code,
        response.statusCode == 401
            ? 'Your session has expired. Sign in again.'
            : 'The school records could not be loaded.',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const SchoolApiException(
        'invalid_api_response',
        'The school server returned an invalid response.',
      );
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  void _requireSchoolId(String schoolId) {
    if (schoolId.trim().isEmpty) {
      throw ArgumentError.value(schoolId, 'schoolId');
    }
  }

  void close() => _client.close();
}

class SchoolStudentPage {
  const SchoolStudentPage({
    required this.students,
    required this.nextCursor,
  });

  final List<CachedStudentRecord> students;
  final String? nextCursor;

  bool get hasMore => nextCursor != null;
}
)
            .hasMatch(operationId.trim())) {
      throw ArgumentError.value(operationId, 'operationId', 'Must be a UUID.');
    }
    final payload = <String, Object?>{
      'admissionNumber': admissionNumber.trim(),
      'displayName': displayName.trim(),
      'classId': classId,
      if (operationId != null) 'operationId': operationId.trim(),
    };
    final body = await _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/students',
      payload,
    );
    for (final key in ['id', 'schoolId', 'admissionNumber', 'displayName', 'studentStatus']) {
      if (body[key] is! String) {
        throw const SchoolApiException(
          'invalid_student_admission_response',
          'The student admission response could not be understood.',
        );
      }
    }
    if (body['schoolId'] != schoolId ||
        body['admissionNumber'] != admissionNumber.trim() ||
        body['displayName'] != displayName.trim()) {
      throw const SchoolApiException(
        'invalid_student_admission_response',
        'The student admission response did not match the submitted record.',
      );
    }
    return body;
  }

  Future<SchoolStudentPage> fetchStudentsPage({
    required String schoolId,
    String? classId,
    String? cursor,
    int limit = 100,
  }) async {
    _requireSchoolId(schoolId);
    if (classId != null && classId.trim().isEmpty) {
      throw ArgumentError.value(classId, 'classId');
    }
    if (cursor != null && cursor.trim().isEmpty) {
      throw ArgumentError.value(cursor, 'cursor');
    }
    if (limit < 1 || limit > 100) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 100.');
    }
    final query = <String, String>{'limit': '$limit'};
    if (classId != null) query['classId'] = classId;
    if (cursor != null) query['cursor'] = cursor;
    final path = '/v1/schools/${Uri.encodeComponent(schoolId)}/students';
    final body = await _getJson(path, query: query);
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_students_response',
        'The student list could not be understood.',
      );
    }
    final fetchedAt = DateTime.now().toUtc().toIso8601String();
    try {
      final students = items.map((item) {
        if (item is! Map) throw const FormatException();
        return CachedStudentRecord(
          id: item['id'] as String,
          schoolId: item['schoolId'] as String,
          admissionNumber: item['admissionNumber'] as String,
          displayName: item['displayName'] as String,
          classId: item['classId'] as String?,
          studentStatus: item['studentStatus'] as String? ?? 'active',
          updatedAt: fetchedAt,
        );
      }).toList(growable: false);
      final nextCursor = body['nextCursor'];
      if (nextCursor != null && nextCursor is! String) {
        throw const FormatException();
      }
      return SchoolStudentPage(
        students: students,
        nextCursor: nextCursor as String?,
      );
    } catch (_) {
      throw const SchoolApiException(
        'invalid_students_response',
        'The student list contained an invalid record.',
      );
    }
  }

  /// Loads school-authorized choices for the marks-entry form.
  Future<Map<String, List<Map<String, Object?>>>> fetchResultEntryOptions(
    String schoolId, {
    String? classId,
  }) async {
    _requireSchoolId(schoolId);
    final query = <String, String>{};
    if (classId != null) query['classId'] = classId;
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/results/options',
      query: query,
    );
    Map<String, List<Map<String, Object?>>> parseList(String key) {
      final raw = body[key];
      if (raw is! List) throw const FormatException();
      return {
        key: raw.map((item) {
          if (item is! Map) throw const FormatException();
          return item.map((k, v) => MapEntry(k.toString(), v));
        }).toList(growable: false),
      };
    }
    try {
      return {
        ...parseList('classes'),
        ...parseList('students'),
        ...parseList('subjects'),
        ...parseList('terms'),
      };
    } catch (_) {
      throw const SchoolApiException(
        'invalid_result_entry_options',
        'The classes, students, subjects or terms could not be loaded.',
      );
    }
  }

  /// Enters a draft or publishes a result; the server enforces school and assignment access.
  Future<Map<String, Object?>> createStudentResult({
    required String schoolId,
    required String studentId,
    required String classId,
    required String subjectId,
    required String termId,
    required String assessmentName,
    required double score,
    required double maximumScore,
    String teacherComment = '',
    bool publish = false,
    String? operationId,
  }) async {
    _requireSchoolId(schoolId);
    if ([studentId, classId, subjectId, termId].any((value) => value.trim().isEmpty) ||
        assessmentName.trim().isEmpty ||
        !score.isFinite || !maximumScore.isFinite ||
        score < 0 || maximumScore <= 0 || score > maximumScore ||
        teacherComment.length > 2000 ||
        (operationId != null && operationId.trim().isEmpty)) {
      throw ArgumentError('Check the result details and score.');
    }
    final body = await _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/results',
      {
        'studentId': studentId,
        'classId': classId,
        'subjectId': subjectId,
        'termId': termId,
        'assessmentName': assessmentName.trim(),
        'score': score,
        'maximumScore': maximumScore,
        'teacherComment': teacherComment.trim(),
        'status': publish ? 'published' : 'draft',
        if (operationId != null) 'operationId': operationId,
      },
    );
    if (body['id'] is! String || body['status'] != (publish ? 'published' : 'draft')) {
      throw const SchoolApiException(
        'invalid_result_response',
        'The saved result response could not be understood.',
      );
    }
    return body;
  }

  /// Updates an existing draft. The server and database reject published rows
  /// and drafts not owned by this signed-in staff member.
  Future<Map<String, Object?>> updateStudentResult({
    required String schoolId,
    required String resultId,
    required String assessmentName,
    required double score,
    required double maximumScore,
    String teacherComment = '',
    bool publish = false,
  }) async {
    _requireSchoolId(schoolId);
    if (resultId.trim().isEmpty || assessmentName.trim().isEmpty ||
        !score.isFinite || !maximumScore.isFinite ||
        score < 0 || maximumScore <= 0 || score > maximumScore ||
        teacherComment.length > 2000) {
      throw ArgumentError('Check the result details and score.');
    }
    final body = await _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/results/${Uri.encodeComponent(resultId)}',
      {
        'assessmentName': assessmentName.trim(),
        'score': score,
        'maximumScore': maximumScore,
        'teacherComment': teacherComment.trim(),
        'status': publish ? 'published' : 'draft',
      },
    );
    if (body['id'] != resultId || body['status'] != (publish ? 'published' : 'draft')) {
      throw const SchoolApiException(
        'invalid_result_update_response',
        'The updated result response could not be understood.',
      );
    }
    return body;
  }

  /// Returns results visible to an administrator or assigned teacher in this school.
  Future<List<Map<String, Object?>>> fetchSchoolResults(
    String schoolId, {
    String? termId,
  }) async {
    _requireSchoolId(schoolId);
    if (termId != null && termId.trim().isEmpty) {
      throw ArgumentError.value(termId, 'termId');
    }
    final query = <String, String>{};
    if (termId != null) query['termId'] = termId;
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/results',
      query: query.isEmpty ? null : query,
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException('invalid_school_results_response', 'The school results list could not be understood.');
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['id', 'studentId', 'studentName', 'subjectName', 'termName', 'assessmentName', 'score', 'maximumScore', 'status', 'recordedBy']) {
          if (row[key] == null) throw const FormatException();
        }
        if (!['draft', 'published'].contains(row['status']) || row['score'] is! String || row['maximumScore'] is! String || row['recordedBy'] is! String) {
          throw const FormatException();
        }
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException('invalid_school_results_response', 'The school results list contained an invalid record.');
    }
  }

  /// Returns published results visible to the signed-in guardian for one verified child.
  Future<List<Map<String, Object?>>> fetchGuardianResults(
    String schoolId, {
    required String studentId,
    String? termId,
  }) async {
    _requireSchoolId(schoolId);
    if (studentId.trim().isEmpty || (termId != null && termId.trim().isEmpty)) {
      throw ArgumentError('Student and optional term identifiers must not be empty.');
    }
    final query = <String, String>{'studentId': studentId};
    if (termId != null) query['termId'] = termId;
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/results',
      query: query,
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_results_response',
        'The results list could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in [
          'id', 'studentId', 'subjectName', 'termName',
          'assessmentName', 'score', 'maximumScore', 'status',
        ]) {
          if (row[key] == null) throw const FormatException();
        }
        if (row['studentId'] != studentId || row['status'] != 'published') {
          throw const FormatException();
        }
        if (row['score'] is! String || row['maximumScore'] is! String) {
          throw const FormatException();
        }
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_results_response',
        'The results list contained an invalid or unpublished record.',
      );
    }
  }

  /// Returns the recent attendance history RLS exposes to this guardian.
  Future<List<Map<String, Object?>>> fetchGuardianAttendance(
    String schoolId, {
    String? studentId,
  }) async {
    _requireSchoolId(schoolId);
    if (studentId != null && studentId.trim().isEmpty) {
      throw ArgumentError.value(studentId, 'studentId');
    }
    final query = <String, String>{};
    if (studentId != null) query['studentId'] = studentId;
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/attendance',
      query: query.isEmpty ? null : query,
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_attendance_response',
        'The attendance history could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['id', 'studentId', 'classId', 'attendanceDate', 'status']) {
          if (row[key] is! String) throw const FormatException();
        }
        if (!['present', 'absent', 'late', 'excused'].contains(row['status'])) {
          throw const FormatException();
        }
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_attendance_response',
        'The attendance history contained an invalid record.',
      );
    }
  }

  Future<Map<String, Object?>> createGuardianLink({
    required String schoolId,
    required String guardianUserId,
    required String studentId,
  }) async {
    _requireSchoolId(schoolId);
    return _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/links',
      {'guardianUserId': guardianUserId, 'studentId': studentId},
    );
  }

  Future<Map<String, Object?>> decideGuardianLink({
    required String schoolId,
    required String linkId,
    required String decision,
  }) async {
    _requireSchoolId(schoolId);
    if (decision != 'verified' && decision != 'rejected') {
      throw ArgumentError.value(decision, 'decision');
    }
    return _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/links/${Uri.encodeComponent(linkId)}',
      {'decision': decision},
    );
  }

  /// Submits a child-link request without revealing whether the learner exists.
  Future<Map<String, Object?>> createGuardianLinkRequest({
    required String schoolId,
    required String admissionNumber,
    required String learnerName,
  }) async {
    _requireSchoolId(schoolId);
    final admission = admissionNumber.trim();
    final name = learnerName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (admission.isEmpty || admission.length > 64 ||
        name.isEmpty || name.length > 160) {
      throw ArgumentError('Enter the admission number and learner full name.');
    }
    return _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/link-requests',
      {'admissionNumber': admission, 'learnerName': name},
    );
  }

  /// Loads only this guardian's own request statuses, or the admin pending queue.
  Future<List<Map<String, Object?>>> fetchGuardianLinkRequests(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/link-requests',
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_link_requests_response',
        'Your child-link requests could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['requestId', 'admissionNumber', 'learnerName', 'status']) {
          if (row[key] is! String) throw const FormatException();
        }
        if (!['pending', 'verified', 'rejected', 'expired'].contains(row['status'])) {
          throw const FormatException();
        }
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_link_requests_response',
        'Your child-link request list contained an invalid record.',
      );
    }
  }

  Future<Map<String, Object?>> decideGuardianLinkRequest({
    required String schoolId,
    required String requestId,
    required String decision,
  }) async {
    _requireSchoolId(schoolId);
    if (requestId.trim().isEmpty ||
        (decision != 'verified' && decision != 'rejected')) {
      throw ArgumentError('Choose a valid child-link request decision.');
    }
    return _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/link-requests/${Uri.encodeComponent(requestId)}',
      {'decision': decision},
    );
  }

  /// Returns active guardian accounts available for linking in this school.
  Future<List<Map<String, Object?>>> fetchGuardianDirectory(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/directory',
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_directory_response',
        'The guardian directory could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        if (row['id'] is! String || row['displayName'] is! String) {
          throw const FormatException();
        }
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_directory_response',
        'The guardian directory contained an invalid record.',
      );
    }
  }

  /// Returns pending guardian-link requests for school-administrator review.
  Future<List<Map<String, Object?>>> fetchPendingGuardianLinks(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/links',
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_links_response',
        'The pending guardian requests could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final row = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['linkId', 'guardianUserId', 'studentId', 'status']) {
          if (row[key] is! String) throw const FormatException();
        }
        if (row['status'] != 'pending') throw const FormatException();
        return row;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_links_response',
        'The pending guardian requests contained an invalid record.',
      );
    }
  }

  /// Returns only school-verified child links for the authenticated guardian.
  Future<List<GuardianLinkedChild>> fetchGuardianChildren(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/guardians/children',
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_guardian_children_response',
        'The linked-child list could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        return GuardianLinkedChild(
          studentId: item['studentId'] as String,
          studentName: item['studentName'] as String,
          admissionNumber: item['admissionNumber'] as String,
        );
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_guardian_children_response',
        'The linked-child list contained an invalid record.',
      );
    }
  }

  /// Issues a fee invoice. The server derives the school and creator from the authenticated session.
  Future<Map<String, Object?>> createFeeInvoice({
    required String schoolId,
    required String studentId,
    required String academicYearId,
    required String termId,
    required String description,
    required int amountDuePesewas,
    String? dueDate,
  }) async {
    _requireSchoolId(schoolId);
    for (final entry in {
      'studentId': studentId,
      'academicYearId': academicYearId,
      'termId': termId,
    }.entries) {
      if (entry.value.trim().isEmpty) {
        throw ArgumentError.value(entry.value, entry.key, 'Must not be empty.');
      }
    }
    final normalizedDescription = description.trim();
    if (normalizedDescription.isEmpty || normalizedDescription.length > 240) {
      throw ArgumentError.value(description, 'description', 'Must be 1–240 characters.');
    }
    if (amountDuePesewas < 1 || amountDuePesewas > 9007199254740991) {
      throw ArgumentError.value(amountDuePesewas, 'amountDuePesewas', 'Must be a positive safe integer of pesewas.');
    }
    if (dueDate != null) {
      final parsedDate = DateTime.tryParse(dueDate);
      if (parsedDate == null || parsedDate.toIso8601String().substring(0, 10) != dueDate) {
        throw ArgumentError.value(dueDate, 'dueDate', 'Must be a real YYYY-MM-DD date.');
      }
    }

    final body = await _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/fees/invoices',
      {
        'studentId': studentId,
        'academicYearId': academicYearId,
        'termId': termId,
        'description': normalizedDescription,
        'amountDuePesewas': amountDuePesewas,
        'dueDate': dueDate,
      },
    );
    if (body['invoiceId'] is! String ||
        body['invoiceNumber'] is! String ||
        body['status'] != 'issued') {
      throw const SchoolApiException(
        'invalid_fee_invoice_response',
        'The school server did not confirm that the invoice was issued.',
      );
    }
    return body;
  }

  Future<List<Map<String, Object?>>> fetchFeeInvoices(String schoolId, {String? studentId}) async {
    _requireSchoolId(schoolId);
    if (studentId != null && studentId.trim().isEmpty) {
      throw ArgumentError.value(studentId, 'studentId');
    }
    final query = <String, String>{};
    if (studentId != null) query['studentId'] = studentId;
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/fees/invoices',
      query: query.isEmpty ? null : query,
    );
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException(
        'invalid_fee_invoices_response',
        'The school fee invoice list could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final invoice = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['invoiceId', 'studentId', 'invoiceNumber', 'description', 'amountDuePesewas', 'amountPaidPesewas', 'balancePesewas', 'currency', 'status']) {
          if (invoice[key] == null) throw const FormatException();
        }
        if (invoice['dueDate'] != null && invoice['dueDate'] is! String) {
          throw const FormatException();
        }
        return invoice;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException(
        'invalid_fee_invoices_response',
        'The school fee invoice list contained an invalid record.',
      );
    }
  }


  /// Fetches the authenticated administrator's school-wide manual payment ledger.
  Future<Map<String, Object?>> fetchFeePayments(
    String schoolId, {
    String? cursor,
    int limit = 50,
  }) async {
    _requireSchoolId(schoolId);
    if (limit < 1 || limit > 100) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 100.');
    }
    if (cursor != null && cursor.trim().isEmpty) {
      throw ArgumentError.value(cursor, 'cursor');
    }
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/fees/payments',
      query: {
        'limit': limit.toString(),
        if (cursor != null) 'cursor': cursor,
      },
    );
    final rawItems = body['items'];
    final nextCursor = body['nextCursor'];
    if (rawItems is! List || (nextCursor != null && nextCursor is! String)) {
      throw const SchoolApiException(
        'invalid_fee_payments_response',
        'The school payment list could not be understood.',
      );
    }
    try {
      final items = rawItems.map((item) {
        if (item is! Map) throw const FormatException();
        final record = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in [
          'paymentId',
          'invoiceId',
          'invoiceNumber',
          'studentId',
          'studentName',
          'amountPaidPesewas',
          'paymentMethod',
          'receiptNumber',
          'serverCreatedAt',
        ]) {
          if (record[key] is! String) throw const FormatException();
        }
        if (record['isReversed'] is! bool) throw const FormatException();
        for (final key in ['referenceNote', 'reversalId', 'amountReversedPesewas', 'reversalReason', 'reversedAt']) {
          if (record[key] != null && record[key] is! String) {
            throw const FormatException();
          }
        }
        if (record['isReversed'] == true &&
            (record['reversalId'] == null ||
             record['amountReversedPesewas'] == null ||
             record['reversalReason'] == null ||
             record['reversedAt'] == null)) {
          throw const FormatException();
        }
        return record;
      }).toList(growable: false);
      return {
        'items': items,
        'nextCursor': nextCursor as String?,
      };
    } catch (_) {
      throw const SchoolApiException(
        'invalid_fee_payments_response',
        'The school payment list contained an invalid record.',
      );
    }
  }

  /// Performs a full ledger reversal. It does not trigger a refund or money transfer.
  Future<Map<String, Object?>> reverseFeePayment({
    required String schoolId,
    required String paymentId,
    required String operationId,
    required String reason,
  }) async {
    _requireSchoolId(schoolId);
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      caseSensitive: false,
    );
    if (!uuid.hasMatch(paymentId)) {
      throw ArgumentError.value(paymentId, 'paymentId', 'Must be a valid UUID.');
    }
    if (!uuid.hasMatch(operationId)) {
      throw ArgumentError.value(operationId, 'operationId', 'Must be a valid UUID.');
    }
    final normalizedReason = reason.trim();
    if (normalizedReason.length < 3 || normalizedReason.length > 500) {
      throw ArgumentError.value(reason, 'reason', 'Must be 3–500 characters.');
    }
    final path = '/v1/schools/' + Uri.encodeComponent(schoolId) +
        '/fees/payments/' + Uri.encodeComponent(paymentId) + '/reversals';
    final body = await _postJson(path, {
      'operationId': operationId,
      'reason': normalizedReason,
    });
    if (!const {'accepted', 'already_applied'}.contains(body['status']) ||
        body['reversalId'] is! String ||
        body['paymentId'] != paymentId ||
        body['invoiceId'] is! String ||
        body['receiptNumber'] is! String ||
        body['amountReversedPesewas'] is! int ||
        body['reason'] != normalizedReason) {
      throw const SchoolApiException(
        'invalid_fee_payment_reversal_response',
        'The server did not confirm the payment reversal.',
      );
    }
    return body;
  }

  Future<List<Map<String, Object?>>> fetchGuardianContactRequests(String schoolId) async {
    _requireSchoolId(schoolId);
    final body = await _getJson('/v1/schools/${Uri.encodeComponent(schoolId)}/contact-requests');
    final items = body['items'];
    if (items is! List) {
      throw const SchoolApiException('invalid_contact_requests_response', 'The school contact request list could not be understood.');
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final record = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in ['requestId', 'subject', 'message', 'status', 'createdAt']) {
          if (record[key] == null) throw const FormatException();
        }
        return record;
      }).toList(growable: false);
    } catch (_) {
      throw const SchoolApiException('invalid_contact_requests_response', 'The school contact request list contained an invalid record.');
    }
  }

  Future<Map<String, Object?>> createGuardianContactRequest({
    required String schoolId,
    required String subject,
    required String message,
    String? studentId,
  }) async {
    _requireSchoolId(schoolId);
    return _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/contact-requests',
      {
        'subject': subject,
        'message': message,
        if (studentId != null) 'studentId': studentId,
      },
    );
  }

  Future<Map<String, Object?>> replyToGuardianContactRequest({
    required String schoolId,
    required String requestId,
    required String staffReply,
    String status = 'responded',
  }) async {
    _requireSchoolId(schoolId);
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(requestId)) {
      throw const SchoolApiException(
        'invalid_contact_request_id',
        'The contact request ID is invalid.',
      );
    }
    return _patchJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/contact-requests/${Uri.encodeComponent(requestId)}',
      {'staffReply': staffReply, 'status': status},
    );
  }

  /// Returns announcements visible under the signed-in member's RLS scope.
  Future<List<Map<String, Object?>>> fetchAnnouncements(String schoolId) =>
      _fetchCommunicationItems(

        schoolId,
        'announcements',
        requiredKeys: const ['id', 'title', 'body', 'publishedAt'],
      );

  /// Returns homework visible under the signed-in member's RLS scope.
  Future<List<Map<String, Object?>>> fetchHomework(String schoolId) =>
      _fetchCommunicationItems(
        schoolId,
        'homework',
        requiredKeys: const ['id', 'classId', 'title', 'instructions', 'publishedAt'],
      );

  Future<List<Map<String, Object?>>> _fetchCommunicationItems(
    String schoolId,
    String resource, {
    required List<String> requiredKeys,
  }) async {
    _requireSchoolId(schoolId);
    final body = await _getJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/$resource',
    );
    final items = body['items'];
    if (items is! List) {
      throw SchoolApiException(
        'invalid_${resource}_response',
        'The school $resource list could not be understood.',
      );
    }
    try {
      return items.map((item) {
        if (item is! Map) throw const FormatException();
        final record = item.map((key, value) => MapEntry(key.toString(), value));
        for (final key in requiredKeys) {
          if (record[key] == null) throw const FormatException();
        }
        return record;
      }).toList(growable: false);
    } catch (_) {
      throw SchoolApiException(
        'invalid_${resource}_response',
        'The school $resource list contained an invalid record.',
      );
    }
  }

  Future<Map<String, Object?>> publishAnnouncement({
    required String schoolId,
    required String title,
    required String body,
    String? classId,
  }) async {
    _requireSchoolId(schoolId);
    return _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/announcements',
      {
        'title': title,
        'body': body,
        if (classId != null) 'classId': classId,
      },
    );
  }

  Future<Map<String, Object?>> publishHomework({
    required String schoolId,
    required String classId,
    required String title,
    required String instructions,
    String? dueDate,
  }) async {
    _requireSchoolId(schoolId);
    return _postJson(
      '/v1/schools/${Uri.encodeComponent(schoolId)}/homework',
      {
        'classId': classId,
        'title': title,
        'instructions': instructions,
        if (dueDate != null) 'dueDate': dueDate,
      },
    );
  }

  Future<Map<String, Object?>> _postJson(
    String path,
    Map<String, Object?> payload,
  ) async {
    final token = (await accessTokenProvider()).trim();
    if (token.isEmpty) {
      throw const SchoolApiException(
        'authentication_required',
        'Sign in again to continue.',
      );
    }
    final response = await _client.post(
      baseUri.resolve(path),
      headers: {
        'authorization': 'Bearer $token',
        'accept': 'application/json',
        'content-type': 'application/json',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(response.body);
    if (response.statusCode != 201 && response.statusCode != 200) {
      final code = decoded is Map && decoded['code'] is String
          ? decoded['code'] as String
          : 'school_api_error';
      throw SchoolApiException(
        code,
        response.statusCode == 401
            ? 'Your session has expired. Sign in again.'
            : 'The school record could not be published.',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map) {
      throw const SchoolApiException(
        'invalid_api_response',
        'The school server returned an invalid response.',
      );
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  Future<Map<String, Object?>> _patchJson(
    String path,
    Map<String, Object?> payload,
  ) async {
    final token = (await accessTokenProvider()).trim();
    if (token.isEmpty) {
      throw const SchoolApiException('authentication_required', 'Sign in again to continue.');
    }
    final response = await _client.patch(
      baseUri.resolve(path),
      headers: {
        'authorization': 'Bearer $token',
        'accept': 'application/json',
        'content-type': 'application/json',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(response.body);
    if (response.statusCode != 200) {
      final code = decoded is Map && decoded['code'] is String
          ? decoded['code'] as String
          : 'school_api_error';
      throw SchoolApiException(
        code,
        response.statusCode == 401
            ? 'Your session has expired. Sign in again.'
            : 'This draft could not be updated. It may have been published or your access may have changed.',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map) {
      throw const SchoolApiException('invalid_api_response', 'The school server returned an invalid response.');
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  Future<Map<String, Object?>> _getJson(
    String path, {
    Map<String, String>? query,
  }) async {
    final token = (await accessTokenProvider()).trim();
    if (token.isEmpty) {
      throw const SchoolApiException(
        'authentication_required',
        'Sign in again to continue.',
      );
    }
    final uri = baseUri.resolve(path).replace(queryParameters: query);
    final response = await _client.get(
      uri,
      headers: {
        'authorization': 'Bearer $token',
        'accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      var code = 'school_api_error';
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['code'] is String) {
          code = decoded['code'] as String;
        }
      } catch (_) {}
      throw SchoolApiException(
        code,
        response.statusCode == 401
            ? 'Your session has expired. Sign in again.'
            : 'The school records could not be loaded.',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const SchoolApiException(
        'invalid_api_response',
        'The school server returned an invalid response.',
      );
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  void _requireSchoolId(String schoolId) {
    if (schoolId.trim().isEmpty) {
      throw ArgumentError.value(schoolId, 'schoolId');
    }
  }

  void close() => _client.close();
}

class SchoolStudentPage {
  const SchoolStudentPage({
    required this.students,
    required this.nextCursor,
  });

  final List<CachedStudentRecord> students;
  final String? nextCursor;

  bool get hasMore => nextCursor != null;
}
