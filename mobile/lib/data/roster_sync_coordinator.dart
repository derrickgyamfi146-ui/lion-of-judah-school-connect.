import '../auth/school_api_client.dart';
import 'school_cache_repository.dart';

typedef FetchSchoolClasses = Future<List<SchoolClassRecord>> Function(
  String schoolId,
);
typedef FetchStudentPage = Future<SchoolStudentPage> Function({
  required String schoolId,
  String? cursor,
  int limit,
});
typedef ReplaceSchoolSnapshot = Future<void> Function({
  required String schoolId,
  required List<SchoolClassRecord> classes,
  required List<CachedStudentRecord> students,
});

/// Downloads a complete authorized roster before replacing the local snapshot.
///
/// The cache is untouched if any page fails, a cursor loops, or the response
/// contains records from another school. The injected cache writer performs
/// the final atomic SQLite replacement.
class SchoolRosterSyncCoordinator {
  SchoolRosterSyncCoordinator({
    required FetchSchoolClasses fetchClasses,
    required FetchStudentPage fetchStudentPage,
    required ReplaceSchoolSnapshot replaceSnapshot,
    this.pageSize = 100,
    this.maxPages = 10000,
  })  : _fetchClasses = fetchClasses,
        _fetchStudentPage = fetchStudentPage,
        _replaceSnapshot = replaceSnapshot {
    if (pageSize < 1 || pageSize > 100) {
      throw ArgumentError.value(pageSize, 'pageSize');
    }
    if (maxPages < 1) {
      throw ArgumentError.value(maxPages, 'maxPages');
    }
  }

  final FetchSchoolClasses _fetchClasses;
  final FetchStudentPage _fetchStudentPage;
  final ReplaceSchoolSnapshot _replaceSnapshot;
  final int pageSize;
  final int maxPages;

  Future<SchoolRosterSyncResult> syncSchool(String schoolId) async {
    if (schoolId.trim().isEmpty) {
      throw ArgumentError.value(schoolId, 'schoolId');
    }

    final classes = await _fetchClasses(schoolId);
    for (final schoolClass in classes) {
      if (schoolClass.schoolId != schoolId) {
        throw const SchoolApiException(
          'roster_school_mismatch',
          'The downloaded class list did not match the selected school.',
        );
      }
    }

    final students = <CachedStudentRecord>[];
    final seenCursors = <String>{};
    String? cursor;
    var pagesFetched = 0;

    while (true) {
      if (pagesFetched >= maxPages) {
        throw const SchoolApiException(
          'roster_page_limit_exceeded',
          'The student list is too large to refresh safely. Try again or contact the school.',
        );
      }

      final page = await _fetchStudentPage(
        schoolId: schoolId,
        cursor: cursor,
        limit: pageSize,
      );
      pagesFetched++;

      for (final student in page.students) {
        if (student.schoolId != schoolId) {
          throw const SchoolApiException(
            'roster_school_mismatch',
            'The downloaded student list did not match the selected school.',
          );
        }
      }
      students.addAll(page.students);

      final nextCursor = page.nextCursor;
      if (nextCursor == null) break;
      if (nextCursor.trim().isEmpty || !seenCursors.add(nextCursor)) {
        throw const SchoolApiException(
          'roster_pagination_loop',
          'The student list could not be refreshed safely. Please try again.',
        );
      }
      cursor = nextCursor;
    }

    await _replaceSnapshot(
      schoolId: schoolId,
      classes: classes,
      students: students,
    );

    return SchoolRosterSyncResult(
      schoolId: schoolId,
      classCount: classes.length,
      studentCount: students.length,
      pagesFetched: pagesFetched,
    );
  }
}

class SchoolRosterSyncResult {
  const SchoolRosterSyncResult({
    required this.schoolId,
    required this.classCount,
    required this.studentCount,
    required this.pagesFetched,
  });

  final String schoolId;
  final int classCount;
  final int studentCount;
  final int pagesFetched;
}
