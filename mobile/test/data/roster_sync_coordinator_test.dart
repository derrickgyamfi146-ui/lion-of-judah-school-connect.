import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/data/school_cache_repository.dart';
import 'package:lion_of_judah_school_connect/data/roster_sync_coordinator.dart';

const schoolId = 'school-1';

SchoolClassRecord sampleClass() => const SchoolClassRecord(
      id: 'class-1',
      schoolId: schoolId,
      name: 'Primary 4',
      updatedAt: '2026-12-02T00:00:00Z',
    );

CachedStudentRecord sampleStudent(String id) => CachedStudentRecord(
      id: id,
      schoolId: schoolId,
      admissionNumber: 'ADM-$id',
      displayName: 'Student $id',
      classId: 'class-1',
      updatedAt: '2026-12-02T00:00:00Z',
    );

void main() {
  test('downloads every page before replacing the local snapshot', () async {
    final requestedCursors = <String?>[];
    var replaceCalls = 0;
    List<CachedStudentRecord> replacedStudents = [];

    final coordinator = SchoolRosterSyncCoordinator(
      fetchClasses: (_) async => [sampleClass()],
      fetchStudentPage: ({
        required schoolId,
        String? cursor,
        int limit = 100,
      }) async {
        requestedCursors.add(cursor);
        if (cursor == null) {
          return SchoolStudentPage(
            students: [sampleStudent('1')],
            nextCursor: 'page-2',
          );
        }
        return SchoolStudentPage(
          students: [sampleStudent('2')],
          nextCursor: null,
        );
      },
      replaceSnapshot: ({
        required schoolId,
        required classes,
        required students,
      }) async {
        replaceCalls++;
        replacedStudents = students;
      },
      pageSize: 25,
    );

    final result = await coordinator.syncSchool(schoolId);

    expect(requestedCursors, [null, 'page-2']);
    expect(replaceCalls, 1);
    expect(replacedStudents, hasLength(2));
    expect(result.classCount, 1);
    expect(result.studentCount, 2);
    expect(result.pagesFetched, 2);
  });

  test('does not replace cache when a later page fails', () async {
    var replaceCalls = 0;
    final coordinator = SchoolRosterSyncCoordinator(
      fetchClasses: (_) async => [sampleClass()],
      fetchStudentPage: ({
        required schoolId,
        String? cursor,
        int limit = 100,
      }) async {
        if (cursor == null) {
          return SchoolStudentPage(
            students: [sampleStudent('1')],
            nextCursor: 'page-2',
          );
        }
        throw StateError('temporary network failure');
      },
      replaceSnapshot: ({
        required schoolId,
        required classes,
        required students,
      }) async {
        replaceCalls++;
      },
    );

    await expectLater(coordinator.syncSchool(schoolId), throwsStateError);
    expect(replaceCalls, 0);
  });

  test('stops repeated cursors without replacing cache', () async {
    var replaceCalls = 0;
    final coordinator = SchoolRosterSyncCoordinator(
      fetchClasses: (_) async => [sampleClass()],
      fetchStudentPage: ({
        required schoolId,
        String? cursor,
        int limit = 100,
      }) async =>
          SchoolStudentPage(
        students: [sampleStudent('1')],
        nextCursor: 'same-cursor',
      ),
      replaceSnapshot: ({
        required schoolId,
        required classes,
        required students,
      }) async {
        replaceCalls++;
      },
    );

    await expectLater(
      coordinator.syncSchool(schoolId),
      throwsA(
        isA<SchoolApiException>().having(
          (error) => error.code,
          'code',
          'roster_pagination_loop',
        ),
      ),
    );
    expect(replaceCalls, 0);
  });

  test('rejects records returned for a different school', () async {
    var replaceCalls = 0;
    final coordinator = SchoolRosterSyncCoordinator(
      fetchClasses: (_) async => [sampleClass()],
      fetchStudentPage: ({
        required schoolId,
        String? cursor,
        int limit = 100,
      }) async =>
          SchoolStudentPage(
        students: [
          CachedStudentRecord(
            id: 'wrong-school-student',
            schoolId: 'another-school',
            admissionNumber: 'ADM-X',
            displayName: 'Wrong School',
            updatedAt: '2026-12-02T00:00:00Z',
          ),
        ],
        nextCursor: null,
      ),
      replaceSnapshot: ({
        required schoolId,
        required classes,
        required students,
      }) async {
        replaceCalls++;
      },
    );

    await expectLater(
      coordinator.syncSchool(schoolId),
      throwsA(isA<SchoolApiException>()),
    );
    expect(replaceCalls, 0);
  });
}
