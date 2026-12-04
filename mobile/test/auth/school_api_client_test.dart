import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';

void main() {
  const responseBody = {
    'user': {
      'id': '10000000-0000-4000-8000-000000000011',
      'display_name': 'School Administrator',
      'account_active': true,
    },
    'memberships': [
      {
        'id': '10000000-0000-4000-8000-000000000021',
        'school_id': '10000000-0000-4000-8000-000000000001',
        'school_name': 'Lion of Judah International School',
        'role': 'school_admin',
        'status': 'active',
      },
    ],
  };

  test('loads account context using a bearer token', () async {
    var requested = false;
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'short-lived-token',
      client: MockClient((request) async {
        requested = true;
        expect(request.url.path, '/v1/me');
        expect(request.headers['authorization'], 'Bearer short-lived-token');
        return http.Response(jsonEncode(responseBody), 200);
      }),
    );

    final account = await client.fetchAccountContext();

    expect(requested, isTrue);
    expect(account.user.displayName, 'School Administrator');
    expect(account.activeMembership?.schoolName, 'Lion of Judah International School');
    expect(account.activeMembership?.role.name, 'schoolAdmin');
    expect(account.canEnterSchoolApp, isTrue);
    client.close();
  });

  test('redeems the initial administrator activation code with authenticated identity', () async {
    const activationCode = 'a'.padRight(43, 'a');
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'firebase-id-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/admin/activation/redeem');
        expect(request.headers['authorization'], 'Bearer firebase-id-token');
        expect(jsonDecode(request.body), {'code': activationCode});
        return http.Response(jsonEncode({'activated': true}), 200);
      }),
    );

    await client.redeemInitialAdminActivationCode(activationCode);
    client.close();
  });

  test('rejects malformed administrator activation codes before network access', () async {
    var requested = false;
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'token',
      client: MockClient((_) async {
        requested = true;
        return http.Response(jsonEncode({'activated': true}), 200);
      }),
    );

    await expectLater(
      client.redeemInitialAdminActivationCode('easy-code'),
      throwsArgumentError,
    );
    expect(requested, isFalse);
    client.close();
  });

  test('rejects an activation response that does not confirm redemption', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'token',
      client: MockClient((_) async =>
          http.Response(jsonEncode({'activated': false}), 200)),
    );

    await expectLater(
      client.redeemInitialAdminActivationCode('b'.padRight(43, 'b')),
      throwsA(isA<SchoolApiException>()),
    );
    client.close();
  });

  test('maps guardian role returned by the API', () async {
    final guardianBody = <String, Object?>{
      'user': <String, Object?>{
        'id': '10000000-0000-4000-8000-000000000011',
        'display_name': 'Parent',
        'account_active': true,
      },
      'memberships': <Map<String, Object?>>[
        {
          'id': '10000000-0000-4000-8000-000000000021',
          'school_id': '10000000-0000-4000-8000-000000000001',
          'school_name': 'Lion of Judah International School',
          'role': 'guardian',
          'status': 'active',
        },
      ],
    };
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'token',
      client: MockClient((_) async => http.Response(jsonEncode(guardianBody), 200)),
    );

    final account = await client.fetchAccountContext();
    expect(account.activeMembership?.role.name, 'parentGuardian');
    client.close();
  });

  test('rejects non-HTTPS API endpoints', () {
    expect(
      () => SchoolApiClient(
        baseUri: Uri.parse('http://api.school.example'),
        accessTokenProvider: () async => 'token',
      ),
      throwsArgumentError,
    );
  });

  test('does not accept an empty access token', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => ' ',
      client: MockClient((_) async => http.Response('{}', 200)),
    );

    await expectLater(
      client.fetchAccountContext(),
      throwsA(isA<SchoolApiException>()),
    );
    client.close();
  });

  test('does not expose server response text on authentication failure', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'expired-token',
      client: MockClient((_) async => http.Response(
        jsonEncode({'code': 'AUTHENTICATION_REQUIRED', 'secret': 'do-not-show'}),
        401,
      )),
    );

    await expectLater(
      client.fetchAccountContext(),
      throwsA(
        isA<SchoolApiException>()
            .having((error) => error.statusCode, 'statusCode', 401)
            .having((error) => error.message, 'message', contains('session has expired'))
            .having((error) => error.toString(), 'safe message', isNot(contains('do-not-show'))),
      ),
    );
    client.close();
  });

  test('loads authorized classes from the school API', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'token',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/schools/10000000-0000-4000-8000-000000000001/classes');
        return http.Response(jsonEncode({
          'items': [
            {
              'id': '10000000-0000-4000-8000-000000000041',
              'schoolId': '10000000-0000-4000-8000-000000000001',
              'name': 'Primary 4',
              'streamName': 'A',
              'isActive': true,
            },
          ],
        }), 200);
      }),
    );

    final classes = await client.fetchSchoolClasses(
      '10000000-0000-4000-8000-000000000001',
    );
    expect(classes, hasLength(1));
    expect(classes.single.name, 'Primary 4');
    expect(classes.single.streamName, 'A');
    client.close();
  });

  test('loads a bounded student page and preserves the next cursor', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'token',
      client: MockClient((request) async {
        expect(request.url.queryParameters['limit'], '25');
        expect(request.url.queryParameters['classId'],
            '10000000-0000-4000-8000-000000000041');
        return http.Response(jsonEncode({
          'items': [
            {
              'id': '10000000-0000-4000-8000-000000000051',
              'schoolId': '10000000-0000-4000-8000-000000000001',
              'admissionNumber': 'LOJ-0001',
              'displayName': 'Synthetic Student',
              'classId': '10000000-0000-4000-8000-000000000041',
              'studentStatus': 'active',
            },
          ],
          'nextCursor': '10000000-0000-4000-8000-000000000051',
        }), 200);
      }),
    );

    final page = await client.fetchStudentsPage(
      schoolId: '10000000-0000-4000-8000-000000000001',
      classId: '10000000-0000-4000-8000-000000000041',
      limit: 25,
    );
    expect(page.students, hasLength(1));
    expect(page.students.single.displayName, 'Synthetic Student');
    expect(page.nextCursor, '10000000-0000-4000-8000-000000000051');
    expect(page.hasMore, isTrue);
    client.close();
  });

  test('loads only the guardian children returned by the verified-link endpoint', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'guardian-token',
      client: MockClient((request) async {
        expect(
          request.url.path,
          '/v1/schools/10000000-0000-4000-8000-000000000001/guardians/children',
        );
        expect(request.headers['authorization'], 'Bearer guardian-token');
        return http.Response(jsonEncode({
          'items': [
            {
              'studentId': '10000000-0000-4000-8000-000000000051',
              'studentName': 'Verified Child',
              'admissionNumber': 'LOJ-0002',
            },
          ],
        }), 200);
      }),
    );
  
    final children = await client.fetchGuardianChildren(
      '10000000-0000-4000-8000-000000000001',
    );
    expect(children, hasLength(1));
    expect(children.single.studentName, 'Verified Child');
    expect(children.single.admissionNumber, 'LOJ-0002');
    client.close();
  });

  test('loads announcements with the authenticated school session', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'guardian-token',
      client: MockClient((request) async {
        expect(request.url.path,
            '/v1/schools/10000000-0000-4000-8000-000000000001/announcements');
        expect(request.headers['authorization'], 'Bearer guardian-token');
        return http.Response(jsonEncode({
          'items': [
            {
              'id': '20000000-0000-4000-8000-000000000071',
              'classId': null,
              'title': 'School notice',
              'body': 'Term opens Monday.',
              'publishedAt': '2026-12-01T08:00:00Z',
            },
          ],
        }), 200);
      }),
    );
    final items = await client.fetchAnnouncements(
      '10000000-0000-4000-8000-000000000001',
    );
    expect(items.single['title'], 'School notice');
    client.close();
  });

  test('loads class homework and rejects malformed records', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'teacher-token',
      client: MockClient((request) async => http.Response(jsonEncode({
        'items': [
          {
            'id': '20000000-0000-4000-8000-000000000081',
            'classId': '10000000-0000-4000-8000-000000000041',
            'title': 'Mathematics',
            'instructions': 'Complete exercise 2.',
            'dueDate': '2026-12-05',
            'publishedAt': '2026-12-01T08:00:00Z',
          },
        ],
      }), 200)),
    );
    final items = await client.fetchHomework(
      '10000000-0000-4000-8000-000000000001',
    );
    expect(items.single['instructions'], 'Complete exercise 2.');
    client.close();

    final malformed = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'teacher-token',
      client: MockClient((_) async => http.Response(
        jsonEncode({'items': [{'id': 'missing-fields'}]}),
        200,
      )),
    );
    await expectLater(
      malformed.fetchHomework('10000000-0000-4000-8000-000000000001'),
      throwsA(isA<SchoolApiException>()),
    );
    malformed.close();
  });


  test('publishes announcements and homework with the signed-in token', () async {
    var calls = 0;
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'staff-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.headers['authorization'], 'Bearer staff-token');
        expect(request.headers['content-type'], 'application/json');
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        if (request.url.path.endsWith('/announcements')) {
          calls++;
          expect(payload['title'], 'Sports day');
          expect(payload['body'], 'Sports day is Friday.');
          expect(payload['classId'], isNull);
          return http.Response(jsonEncode({'id': 'notice-1', ...payload}), 201);
        }
        calls++;
        expect(request.url.path.endsWith('/homework'), isTrue);
        expect(payload['classId'], '10000000-0000-4000-8000-000000000041');
        expect(payload['dueDate'], '2026-12-05');
        return http.Response(jsonEncode({'id': 'homework-1', ...payload}), 201);
      }),
    );

    final announcement = await client.publishAnnouncement(
      schoolId: '10000000-0000-4000-8000-000000000001',
      title: 'Sports day',
      body: 'Sports day is Friday.',
    );
    final homework = await client.publishHomework(
      schoolId: '10000000-0000-4000-8000-000000000001',
      classId: '10000000-0000-4000-8000-000000000041',
      title: 'Mathematics',
      instructions: 'Complete exercise 2.',
      dueDate: '2026-12-05',
    );
    expect(announcement['id'], 'notice-1');
    expect(homework['id'], 'homework-1');
    expect(calls, 2);
    client.close();
  });

  test('loads guardian attendance history with optional child filter', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'guardian-token',
      client: MockClient((request) async {
        expect(request.url.path,
            '/v1/schools/10000000-0000-4000-8000-000000000001/attendance');
        expect(request.url.queryParameters['studentId'],
            '10000000-0000-4000-8000-000000000051');
        expect(request.headers['authorization'], 'Bearer guardian-token');
        return http.Response(jsonEncode({
          'items': [
            {
              'id': '20000000-0000-4000-8000-000000000071',
              'studentId': '10000000-0000-4000-8000-000000000051',
              'classId': '10000000-0000-4000-8000-000000000041',
              'attendanceDate': '2026-12-01',
              'status': 'present',
              'reason': null,
            },
          ],
          'nextCursor': null,
        }), 200);
      }),
    );
    final records = await client.fetchGuardianAttendance(
      '10000000-0000-4000-8000-000000000001',
      studentId: '10000000-0000-4000-8000-000000000051',
    );
    expect(records.single['status'], 'present');
    expect(records.single['attendanceDate'], '2026-12-01');
    client.close();
  });



  test('loads only published results for the selected verified child', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'guardian-token',
      client: MockClient((request) async {
        expect(request.url.path,
            '/v1/schools/10000000-0000-4000-8000-000000000001/results');
        expect(request.url.queryParameters['studentId'],
            '10000000-0000-4000-8000-000000000051');
        expect(request.url.queryParameters['termId'],
            '30000000-0000-4000-8000-000000000033');
        expect(request.headers['authorization'], 'Bearer guardian-token');
        return http.Response(jsonEncode({
          'items': [
            {
              'id': '20000000-0000-4000-8000-000000000071',
              'studentId': '10000000-0000-4000-8000-000000000051',
              'subjectName': 'Mathematics',
              'termName': 'Term 1',
              'assessmentName': 'Examination',
              'score': '85.00',
              'maximumScore': '100.00',
              'teacherComment': 'Good progress',
              'status': 'published',
            },
          ],
        }), 200);
      }),
    );
    final results = await client.fetchGuardianResults(
      '10000000-0000-4000-8000-000000000001',
      studentId: '10000000-0000-4000-8000-000000000051',
      termId: '30000000-0000-4000-8000-000000000033',
    );
    expect(results.single['subjectName'], 'Mathematics');
    expect(results.single['status'], 'published');
    client.close();
  });

  test('loads authorized class, student, subject and term choices', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'teacher-token',
      client: MockClient((request) async {
        expect(request.url.path,
            '/v1/schools/10000000-0000-4000-8000-000000000001/results/options');
        expect(request.url.queryParameters['classId'],
            '10000000-0000-4000-8000-000000000041');
        expect(request.headers['authorization'], 'Bearer teacher-token');
        return http.Response(jsonEncode({
          'classes': [{'id': '10000000-0000-4000-8000-000000000041', 'name': 'Primary 4'}],
          'students': [{'id': '10000000-0000-4000-8000-000000000051', 'displayName': 'Ama'}],
          'subjects': [{'id': '10000000-0000-4000-8000-000000000061', 'name': 'Mathematics'}],
          'terms': [{'id': '30000000-0000-4000-8000-000000000071', 'name': 'Term 1'}],
        }), 200);
      }),
    );
    final options = await client.fetchResultEntryOptions(
      '10000000-0000-4000-8000-000000000001',
      classId: '10000000-0000-4000-8000-000000000041',
    );
    expect(options['classes']!.single['name'], 'Primary 4');
    expect(options['students']!.single['displayName'], 'Ama');
    expect(options['subjects']!.single['name'], 'Mathematics');
    expect(options['terms']!.single['name'], 'Term 1');
    client.close();
  });

  test('sends a stable operation ID when syncing an offline result draft', () async {
    const operationId = '40000000-0000-4000-8000-000000000001';
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'teacher-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path,
            '/v1/schools/10000000-0000-4000-8000-000000000001/results');
        expect(request.headers['authorization'], 'Bearer teacher-token');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['operationId'], operationId);
        expect(body['status'], 'draft');
        return http.Response(jsonEncode({
          'id': '50000000-0000-4000-8000-000000000001',
          'operationId': operationId,
          'status': 'draft',
        }), 201);
      }),
    );
    final result = await client.createStudentResult(
      schoolId: '10000000-0000-4000-8000-000000000001',
      studentId: '10000000-0000-4000-8000-000000000051',
      classId: '10000000-0000-4000-8000-000000000041',
      subjectId: '10000000-0000-4000-8000-000000000081',
      termId: '30000000-0000-4000-8000-000000000033',
      assessmentName: 'Mid-term test',
      score: 18,
      maximumScore: 20,
      operationId: operationId,
    );
    expect(result['operationId'], operationId);
    client.close();
  });


  test('updates and publishes an existing result draft with bearer authentication', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'teacher-token',
      client: MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/v1/schools/10000000-0000-4000-8000-000000000001/results/20000000-0000-4000-8000-000000000071');
        expect(request.headers['authorization'], 'Bearer teacher-token');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['status'], 'published');
        expect(body['score'], 19);
        return http.Response(jsonEncode({
          'id': '20000000-0000-4000-8000-000000000071',
          'status': 'published',
        }), 200);
      }),
    );
    final result = await client.updateStudentResult(
      schoolId: '10000000-0000-4000-8000-000000000001',
      resultId: '20000000-0000-4000-8000-000000000071',
      assessmentName: 'Mid-term',
      score: 19,
      maximumScore: 20,
      teacherComment: 'Excellent',
      publish: true,
    );
    expect(result['status'], 'published');
    client.close();
  });

  test('loads school results for staff and validates draft and published status', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'staff-token',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/schools/10000000-0000-4000-8000-000000000001/results');
        expect(request.headers['authorization'], 'Bearer staff-token');
        return http.Response(jsonEncode({
          'items': [
            {
              'id': '20000000-0000-4000-8000-000000000071',
              'studentId': '20000000-0000-4000-8000-000000000051',
              'studentName': 'Test Learner',
              'subjectName': 'Mathematics',
              'termName': 'Term 1',
              'assessmentName': 'Mid-term',
              'score': '18.00',
              'maximumScore': '20.00',
              'status': 'draft',
              'recordedBy': '10000000-0000-4000-8000-000000000011',
            },
          ],
        }), 200);
      }),
    );

    final rows = await client.fetchSchoolResults(
      '10000000-0000-4000-8000-000000000001',
    );
    expect(rows, hasLength(1));
    expect(rows.single['studentName'], 'Test Learner');
    expect(rows.single['status'], 'draft');
    expect(rows.single['recordedBy'], '10000000-0000-4000-8000-000000000011');
    client.close();
  });


  test('creates school academic years, terms, classes and subjects using bearer auth', () async {
    final paths = <String>[];
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        paths.add(request.url.path);
        expect(request.method, 'POST');
        expect(request.headers['authorization'], 'Bearer admin-token');
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        expect(payload, isNotEmpty);
        return http.Response(jsonEncode({'id': '20000000-0000-4000-8000-000000000001'}), 201);
      }),
    );
    const schoolId = '10000000-0000-4000-8000-000000000001';
    const yearId = '20000000-0000-4000-8000-000000000002';
    await client.createAcademicYear(
      schoolId: schoolId,
      name: '2026/2027',
      startDate: '2026-09-01',
      endDate: '2027-07-31',
    );
    await client.createSchoolTerm(
      schoolId: schoolId,
      academicYearId: yearId,
      name: 'Term 1',
      startDate: '2026-09-01',
      endDate: '2026-12-15',
    );
    await client.createSchoolClass(
      schoolId: schoolId,
      academicYearId: yearId,
      name: 'JHS 1',
      streamName: 'A',
    );
    await client.createSchoolSubject(
      schoolId: schoolId,
      name: 'English',
      code: 'ENG',
    );
    expect(paths, [
      '/v1/schools/$schoolId/academic-years',
      '/v1/schools/$schoolId/terms',
      '/v1/schools/$schoolId/classes',
      '/v1/schools/$schoolId/subjects',
    ]);
    client.close();
  });

  test('loads academic years, terms filtered by year and active subjects', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/academic-years')) {
          return http.Response(jsonEncode({'items': [{'id': 'year-1', 'name': '2026/2027'}]}), 200);
        }
        if (request.url.path.endsWith('/terms')) {
          expect(request.url.queryParameters['academicYearId'], 'year-1');
          return http.Response(jsonEncode({'items': [{'id': 'term-1', 'name': 'Term 1'}]}), 200);
        }
        expect(request.url.path.endsWith('/subjects'), isTrue);
        return http.Response(jsonEncode({'items': [{'id': 'subject-1', 'name': 'English'}]}), 200);
      }),
    );
    const schoolId = '10000000-0000-4000-8000-000000000001';
    expect((await client.fetchAcademicYears(schoolId)).single['name'], '2026/2027');
    expect((await client.fetchSchoolTerms(schoolId, academicYearId: 'year-1')).single['name'], 'Term 1');
    expect((await client.fetchSchoolSubjects(schoolId)).single['name'], 'English');
    client.close();
  });

  test('loads the administrator teacher directory and teaching assignments', () async {
    var calls = 0;
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer admin-token');
        if (request.url.path.endsWith('/teachers')) {
          calls++;
          return http.Response(jsonEncode({
            'items': [
              {
                'id': '10000000-0000-4000-8000-000000000002',
                'displayName': 'Teacher One',
                'staffNumber': 'T-001',
              },
            ],
          }), 200);
        }
        expect(request.url.path.endsWith('/teaching-assignments'), isTrue);
        calls++;
        return http.Response(jsonEncode({
          'items': [
            {
              'id': '20000000-0000-4000-8000-000000000091',
              'staffUserId': '10000000-0000-4000-8000-000000000002',
              'classId': '20000000-0000-4000-8000-000000000041',
              'className': 'JHS 1',
              'subjectId': '20000000-0000-4000-8000-000000000061',
              'subjectName': 'English',
              'academicYearId': '20000000-0000-4000-8000-000000000001',
              'academicYearName': '2026/2027',
              'status': 'active',
            },
          ],
        }), 200);
      }),
    );
    final teachers = await client.fetchSchoolTeachers(
      '10000000-0000-4000-8000-000000000001',
    );
    final assignments = await client.fetchTeachingAssignments(
      '10000000-0000-4000-8000-000000000001',
    );
    expect(teachers.single['displayName'], 'Teacher One');
    expect(assignments.single['subjectName'], 'English');
    expect(calls, 2);
    client.close();
  });

  test('fetches the administrator staff directory with the authenticated school API', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/schools/10000000-0000-4000-8000-000000000001/staff');
        expect(request.headers['authorization'], 'Bearer admin-token');
        return http.Response(jsonEncode({'items': [
          {
            'id': '10000000-0000-4000-8000-000000000002',
            'displayName': 'Teacher One',
            'role': 'teacher',
            'staffNumber': 'T-001',
            'employmentStatus': 'active',
            'membershipStatus': 'active',
            'accountActive': true,
          },
        ]}), 200);
      }),
    );
    final staff = await client.fetchSchoolStaff('10000000-0000-4000-8000-000000000001');
    expect(staff.single['displayName'], 'Teacher One');
    expect(staff.single['role'], 'teacher');
    client.close();
  });

  test('updates employment status without using the school membership endpoint', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(
          request.url.path,
          '/v1/schools/10000000-0000-4000-8000-000000000001/staff/10000000-0000-4000-8000-000000000002/employment-status',
        );
        expect(request.headers['authorization'], 'Bearer admin-token');
        expect(jsonDecode(request.body), {'status': 'suspended'});
        return http.Response(jsonEncode({
          'staffUserId': '10000000-0000-4000-8000-000000000002',
          'staffProfileId': '30000000-0000-4000-8000-000000000003',
          'employmentStatus': 'suspended',
          'previousStatus': 'active',
          'changed': true,
        }), 200);
      }),
    );

    final result = await client.updateSchoolStaffEmploymentStatus(
      schoolId: '10000000-0000-4000-8000-000000000001',
      staffUserId: '10000000-0000-4000-8000-000000000002',
      status: 'suspended',
    );
    expect(result['employmentStatus'], 'suspended');
    expect(result['changed'], true);
    client.close();
  });

  test('rejects unsupported employment status before making an API request', () {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((_) async => http.Response('{}', 500)),
    );
    expect(
      () => client.updateSchoolStaffEmploymentStatus(
        schoolId: '10000000-0000-4000-8000-000000000001',
        staffUserId: '10000000-0000-4000-8000-000000000002',
        status: 'revoked',
      ),
      throwsArgumentError,
    );
    client.close();
  });

  test('creates a teaching assignment using the authenticated API session', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/schools/10000000-0000-4000-8000-000000000001/teaching-assignments');
        expect(request.headers['authorization'], 'Bearer admin-token');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['staffUserId'], '10000000-0000-4000-8000-000000000002');
        expect(body['classId'], '20000000-0000-4000-8000-000000000041');
        expect(body['subjectId'], '20000000-0000-4000-8000-000000000061');
        expect(body['academicYearId'], '20000000-0000-4000-8000-000000000001');
        return http.Response(jsonEncode({'id': '20000000-0000-4000-8000-000000000091'}), 201);
      }),
    );
    final result = await client.createTeachingAssignment(
      schoolId: '10000000-0000-4000-8000-000000000001',
      staffUserId: '10000000-0000-4000-8000-000000000002',
      classId: '20000000-0000-4000-8000-000000000041',
      subjectId: '20000000-0000-4000-8000-000000000061',
      academicYearId: '20000000-0000-4000-8000-000000000001',
    );
    expect(result['id'], '20000000-0000-4000-8000-000000000091');
    client.close();
  });

  test('updates teaching assignment status using authenticated PATCH', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/v1/schools/10000000-0000-4000-8000-000000000001/teaching-assignments/20000000-0000-4000-8000-000000000091');
        expect(request.headers['authorization'], 'Bearer admin-token');
        expect(jsonDecode(request.body), {'status': 'inactive'});
        return http.Response(jsonEncode({
          'id': '20000000-0000-4000-8000-000000000091',
          'status': 'inactive',
        }), 200);
      }),
    );
    final result = await client.updateTeachingAssignmentStatus(
      schoolId: '10000000-0000-4000-8000-000000000001',
      assignmentId: '20000000-0000-4000-8000-000000000091',
      status: 'inactive',
    );
    expect(result['status'], 'inactive');
    client.close();
  });

  test('rejects an unsupported teaching assignment status locally', () {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
    );
    expect(
      () => client.updateTeachingAssignmentStatus(
        schoolId: '10000000-0000-4000-8000-000000000001',
        assignmentId: '20000000-0000-4000-8000-000000000091',
        status: 'deleted',
      ),
      throwsArgumentError,
    );
    client.close();
  });

  test('registers a student using the authenticated school administrator session', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path,
            '/v1/schools/10000000-0000-4000-8000-000000000001/students');
        expect(request.headers['authorization'], 'Bearer admin-token');
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        expect(payload['admissionNumber'], 'LOJ-2027-001');
        expect(payload['displayName'], 'Synthetic Learner');
        expect(payload['classId'], '10000000-0000-4000-8000-000000000041');
        expect(payload['operationId'], '40000000-0000-4000-8000-000000000001');
        return http.Response(jsonEncode({
          'id': '20000000-0000-4000-8000-000000000051',
          'schoolId': '10000000-0000-4000-8000-000000000001',
          'admissionNumber': 'LOJ-2027-001',
          'displayName': 'Synthetic Learner',
          'classId': '10000000-0000-4000-8000-000000000041',
          'studentStatus': 'active',
        }), 201);
      }),
    );
    final student = await client.createSchoolStudent(
      schoolId: '10000000-0000-4000-8000-000000000001',
      admissionNumber: ' LOJ-2027-001 ',
      displayName: ' Synthetic Learner ',
      classId: '10000000-0000-4000-8000-000000000041',
      operationId: '40000000-0000-4000-8000-000000000001',
    );
    expect(student['studentStatus'], 'active');
    client.close();
  });

  test('rejects malformed student admission responses', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((_) async => http.Response(jsonEncode({'id': 'only-id'}), 201)),
    );
    await expectLater(
      client.createSchoolStudent(
        schoolId: '10000000-0000-4000-8000-000000000001',
        admissionNumber: 'LOJ-001',
        displayName: 'Synthetic Learner',
      ),
      throwsA(isA<SchoolApiException>()),
    );
    client.close();
  });


  test('rejects unpublished or another child’s results in a guardian response', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'guardian-token',
      client: MockClient((request) async => http.Response(jsonEncode({
        'items': [
          {
            'id': '20000000-0000-4000-8000-000000000071',
            'studentId': '10000000-0000-4000-8000-000000000051',
            'subjectName': 'Mathematics',
            'termName': 'Term 1',
            'assessmentName': 'Draft test',
            'score': '85.00',
            'maximumScore': '100.00',
            'status': 'draft',
          },
        ],
      }), 200)),
    );

    await expectLater(
      client.fetchGuardianResults(
        '10000000-0000-4000-8000-000000000001',
        studentId: '10000000-0000-4000-8000-000000000051',
      ),
      throwsA(isA<SchoolApiException>()),
    );
    client.close();

    final mismatchedClient = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'guardian-token',
      client: MockClient((request) async => http.Response(jsonEncode({
        'items': [
          {
            'id': '20000000-0000-4000-8000-000000000072',
            'studentId': '10000000-0000-4000-8000-000000000099',
            'subjectName': 'English',
            'termName': 'Term 1',
            'assessmentName': 'Test',
            'score': '70.00',
            'maximumScore': '100.00',
            'status': 'published',
          },
        ],
      }), 200)),
    );

    await expectLater(
      mismatchedClient.fetchGuardianResults(
        '10000000-0000-4000-8000-000000000001',
        studentId: '10000000-0000-4000-8000-000000000051',
      ),
      throwsA(isA<SchoolApiException>()),
    );
    mismatchedClient.close();
  });


  test('submits guardian child-link request with bearer token and normalized fields', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'parent-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/schools/10000000-0000-4000-8000-000000000001/guardians/link-requests');
        expect(request.headers['authorization'], 'Bearer parent-token');
        expect(jsonDecode(request.body), {
          'admissionNumber': 'LOJ-001',
          'learnerName': 'Ama Mensah',
        });
        return http.Response(jsonEncode({'message': 'Your request has been sent.'}), 201);
      }),
    );
    final result = await client.createGuardianLinkRequest(
      schoolId: '10000000-0000-4000-8000-000000000001',
      admissionNumber: ' LOJ-001 ',
      learnerName: '  Ama   Mensah ',
    );
    expect(result['message'], 'Your request has been sent.');
    client.close();
  });

  test('loads and validates only the guardian request status fields', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'parent-token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.headers['authorization'], 'Bearer parent-token');
        expect(request.url.path.endsWith('/guardians/link-requests'), isTrue);
        return http.Response(jsonEncode({'items': [
          {
            'requestId': '20000000-0000-4000-8000-000000000001',
            'admissionNumber': 'LOJ-001',
            'learnerName': 'Ama Mensah',
            'status': 'pending',
          },
        ]}), 200);
      }),
    );
    final rows = await client.fetchGuardianLinkRequests(
      '10000000-0000-4000-8000-000000000001',
    );
    expect(rows.single['status'], 'pending');
    expect(rows.single['learnerName'], 'Ama Mensah');
    client.close();
  });


  test('loads parent-visible announcements and homework with the authenticated session', () async {
    final requestedPaths = <String>[];
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'parent-token',
      client: MockClient((request) async {
        requestedPaths.add(request.url.path);
        expect(request.headers['authorization'], 'Bearer parent-token');
        if (request.url.path.endsWith('/announcements')) {
          return http.Response(jsonEncode({
            'items': [{
              'id': '20000000-0000-4000-8000-000000000071',
              'title': 'School meeting',
              'body': 'Parents meeting on Friday.',
              'publishedAt': '2026-12-01T09:00:00Z',
            }],
          }), 200);
        }
        expect(request.url.path.endsWith('/homework'), isTrue);
        return http.Response(jsonEncode({
          'items': [{
            'id': '20000000-0000-4000-8000-000000000081',
            'classId': '20000000-0000-4000-8000-000000000041',
            'title': 'Mathematics',
            'instructions': 'Complete exercise 1.',
            'publishedAt': '2026-12-01T09:00:00Z',
            'dueDate': '2026-12-05',
          }],
        }), 200);
      }),
    );
    const schoolId = '10000000-0000-4000-8000-000000000001';
    final announcements = await client.fetchAnnouncements(schoolId);
    final homework = await client.fetchHomework(schoolId);
    expect(announcements.single['title'], 'School meeting');
    expect(homework.single['title'], 'Mathematics');
    expect(homework.single['dueDate'], '2026-12-05');
    expect(requestedPaths, [
      '/v1/schools/$schoolId/announcements',
      '/v1/schools/$schoolId/homework',
    ]);
    client.close();
  });



  test('loads the minimal school member directory with the signed-in token', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/schools/10000000-0000-4000-8000-000000000001/members');
        expect(request.headers['authorization'], 'Bearer admin-token');
        return http.Response(jsonEncode({
          'items': [
            {
              'id': '20000000-0000-4000-8000-000000000002',
              'displayName': 'Synthetic Teacher',
              'role': 'teacher',
              'status': 'active',
              'accountActive': true,
            },
          ],
        }), 200);
      }),
    );
    final members = await client.fetchSchoolMembers('10000000-0000-4000-8000-000000000001');
    expect(members.single['displayName'], 'Synthetic Teacher');
    expect(members.single['status'], 'active');
    client.close();
  });

  test('rejects malformed school member directory responses', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((_) async => http.Response(jsonEncode({
        'items': [{'id': 'missing-fields'}],
      }), 200)),
    );
    await expectLater(
      client.fetchSchoolMembers('10000000-0000-4000-8000-000000000001'),
      throwsA(isA<SchoolApiException>()),
    );
    client.close();
  });

  test('sends only an allowed suspension or revocation status', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/v1/schools/10000000-0000-4000-8000-000000000001/members/20000000-0000-4000-8000-000000000002');
        expect(jsonDecode(request.body), {'status': 'suspended'});
        return http.Response(jsonEncode({'status': 'suspended', 'changed': true}), 200);
      }),
    );
    final result = await client.updateSchoolMemberStatus(
      schoolId: '10000000-0000-4000-8000-000000000001',
      memberUserId: '20000000-0000-4000-8000-000000000002',
      status: 'suspended',
    );
    expect(result['changed'], true);
    expect(
      () => client.updateSchoolMemberStatus(
        schoolId: '10000000-0000-4000-8000-000000000001',
        memberUserId: '20000000-0000-4000-8000-000000000002',
        status: 'active',
      ),
      throwsArgumentError,
    );
    client.close();
  });

  test('creates a fee invoice with the signed-in bearer token and pesewa amount', () async {
    const schoolId = '10000000-0000-4000-8000-000000000001';
    const studentId = '20000000-0000-4000-8000-000000000051';
    const yearId = '30000000-0000-4000-8000-000000000021';
    const termId = '30000000-0000-4000-8000-000000000031';
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-fee-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/schools/$schoolId/fees/invoices');
        expect(request.headers['authorization'], 'Bearer admin-fee-token');
        expect(request.headers['content-type'], 'application/json');
        expect(jsonDecode(request.body), {
          'studentId': studentId,
          'academicYearId': yearId,
          'termId': termId,
          'description': 'Term 1 tuition',
          'amountDuePesewas': 150050,
          'dueDate': '2027-01-15',
        });
        return http.Response(jsonEncode({
          'invoiceId': '40000000-0000-4000-8000-000000000001',
          'invoiceNumber': 'INV-TEST-001',
          'status': 'issued',
        }), 201);
      }),
    );

    final result = await client.createFeeInvoice(
      schoolId: schoolId,
      studentId: studentId,
      academicYearId: yearId,
      termId: termId,
      description: '  Term 1 tuition  ',
      amountDuePesewas: 150050,
      dueDate: '2027-01-15',
    );

    expect(result['invoiceNumber'], 'INV-TEST-001');
    expect(result['status'], 'issued');
    client.close();
  });

  test('rejects invalid invoice amount, description and calendar date locally', () async {
    var tokenRequested = false;
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async {
        tokenRequested = true;
        return 'admin-fee-token';
      },
      client: MockClient((_) async => http.Response('{}', 500)),
    );

    Future<void> create({int amount = 10000, String description = 'Tuition', String? dueDate}) async {
      await client.createFeeInvoice(
        schoolId: '10000000-0000-4000-8000-000000000001',
        studentId: '20000000-0000-4000-8000-000000000051',
        academicYearId: '30000000-0000-4000-8000-000000000021',
        termId: '30000000-0000-4000-8000-000000000031',
        description: description,
        amountDuePesewas: amount,
        dueDate: dueDate,
      );
    }

    await expectLater(create(amount: 0), throwsArgumentError);
    await expectLater(create(description: '   '), throwsArgumentError);
    await expectLater(create(dueDate: '2027-02-30'), throwsArgumentError);
    expect(tokenRequested, isFalse);
    client.close();
  });

  test('rejects a fee invoice response that does not confirm issuance', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-fee-token',
      client: MockClient((_) async => http.Response(
        jsonEncode({'invoiceId': 'missing-status'}),
        201,
      )),
    );

    await expectLater(
      client.createFeeInvoice(
        schoolId: '10000000-0000-4000-8000-000000000001',
        studentId: '20000000-0000-4000-8000-000000000051',
        academicYearId: '30000000-0000-4000-8000-000000000021',
        termId: '30000000-0000-4000-8000-000000000031',
        description: 'Tuition',
        amountDuePesewas: 10000,
      ),
      throwsA(isA<SchoolApiException>()),
    );
    client.close();
  });

  test('loads the administrator payment ledger with cursor and reversal status', () async {
    const schoolId = '10000000-0000-4000-8000-000000000001';
    const paymentId = '20000000-0000-4000-8000-000000000101';
    var requested = false;
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-fee-token',
      client: MockClient((request) async {
        requested = true;
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/schools/$schoolId/fees/payments');
        expect(request.url.queryParameters['limit'], '25');
        expect(request.url.queryParameters['cursor'], 'next|cursor');
        expect(request.headers['authorization'], 'Bearer admin-fee-token');
        return http.Response(jsonEncode({
          'items': [
            {
              'paymentId': paymentId,
              'invoiceId': '30000000-0000-4000-8000-000000000101',
              'invoiceNumber': 'INV-001',
              'studentId': '40000000-0000-4000-8000-000000000101',
              'studentName': 'Synthetic Learner',
              'amountPaidPesewas': '12550',
              'paymentMethod': 'cash',
              'receiptNumber': 'RCPT-001',
              'referenceNote': null,
              'serverCreatedAt': '2026-12-02T10:00:00.000Z',
              'reversalId': '50000000-0000-4000-8000-000000000101',
              'amountReversedPesewas': '12550',
              'reversalReason': 'Duplicate entry',
              'reversedAt': '2026-12-02T11:00:00.000Z',
              'isReversed': true,
            },
          ],
          'nextCursor': null,
        }), 200);
      }),
    );

    final result = await client.fetchFeePayments(
      schoolId,
      cursor: 'next|cursor',
      limit: 25,
    );

    expect(requested, isTrue);
    final items = result['items'] as List<Map<String, Object?>>;
    expect(items.single['paymentId'], paymentId);
    expect(items.single['isReversed'], isTrue);
    expect(items.single['reversalReason'], 'Duplicate entry');
    expect(result['nextCursor'], isNull);
    client.close();
  });

  test('sends an authenticated full fee payment reversal with only operation and reason', () async {
    const schoolId = '10000000-0000-4000-8000-000000000001';
    const paymentId = '20000000-0000-4000-8000-000000000101';
    const operationId = '60000000-0000-4000-8000-000000000101';
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-fee-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url.path,
          '/v1/schools/$schoolId/fees/payments/$paymentId/reversals',
        );
        expect(request.headers['authorization'], 'Bearer admin-fee-token');
        expect(jsonDecode(request.body), {
          'operationId': operationId,
          'reason': 'Duplicate manual payment entry',
        });
        return http.Response(jsonEncode({
          'status': 'accepted',
          'reversalId': '50000000-0000-4000-8000-000000000101',
          'paymentId': paymentId,
          'invoiceId': '30000000-0000-4000-8000-000000000101',
          'receiptNumber': 'RCPT-001',
          'amountReversedPesewas': 12550,
          'reason': 'Duplicate manual payment entry',
        }), 200);
      }),
    );

    final result = await client.reverseFeePayment(
      schoolId: schoolId,
      paymentId: paymentId,
      operationId: operationId,
      reason: '  Duplicate manual payment entry  ',
    );

    expect(result['status'], 'accepted');
    expect(result['amountReversedPesewas'], 12550);
    client.close();
  });

  test('rejects invalid reversal input before contacting the API', () async {
    var tokenRequested = false;
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async {
        tokenRequested = true;
        return 'admin-fee-token';
      },
      client: MockClient((_) async => http.Response('{}', 500)),
    );

    Future<void> reverse({String paymentId = '20000000-0000-4000-8000-000000000101', String reason = 'Valid reason'}) =>
        client.reverseFeePayment(
          schoolId: '10000000-0000-4000-8000-000000000001',
          paymentId: paymentId,
          operationId: '60000000-0000-4000-8000-000000000101',
          reason: reason,
        );

    await expectLater(reverse(paymentId: 'bad-id'), throwsArgumentError);
    await expectLater(reverse(reason: '  '), throwsArgumentError);
    expect(tokenRequested, isFalse);
    client.close();
  });

}
