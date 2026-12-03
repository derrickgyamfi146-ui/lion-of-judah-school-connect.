// ignore_for_file: deprecated_member_use

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/school/teacher_results_review_screen.dart';

const schoolId = '10000000-0000-4000-8000-000000000001';
const resultId = '20000000-0000-4000-8000-000000000001';
const studentId = '30000000-0000-4000-8000-000000000001';
const teacherId = '40000000-0000-4000-8000-000000000001';

Map<String, Object?> _result({required bool published}) => {
  'id': resultId,
  'studentId': studentId,
  'studentName': 'Synthetic Learner',
  'classId': '50000000-0000-4000-8000-000000000001',
  'subjectName': 'Mathematics',
  'termName': 'Term 1',
  'assessmentName': 'Mid-term test',
  'score': published ? '18.00' : '15.00',
  'maximumScore': '20.00',
  'teacherComment': published ? 'Updated comment' : 'Original comment',
  'status': published ? 'published' : 'draft',
  'publishedAt': published ? '2026-12-03T10:00:00.000Z' : null,
  'recordedBy': teacherId,
};

void main() {
  testWidgets('teacher edits and publishes own draft without disposing dialog fields early',
      (tester) async {
    var published = false;
    var patchRequests = 0;
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'test-teacher-token',
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer test-teacher-token');
        if (request.method == 'GET' && request.url.path == '/v1/schools/$schoolId/results') {
          return http.Response(jsonEncode({'items': [_result(published: published)]}), 200);
        }
        if (request.method == 'PATCH' &&
            request.url.path == '/v1/schools/$schoolId/results/$resultId') {
          patchRequests++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body, {
            'assessmentName': 'End of term exam',
            'score': 18.0,
            'maximumScore': 20.0,
            'teacherComment': 'Very good progress',
            'status': 'published',
          });
          published = true;
          return http.Response(jsonEncode({
            'id': resultId,
            'status': 'published',
            'publishedAt': '2026-12-03T10:00:00.000Z',
          }), 200);
        }
        return http.Response(jsonEncode({'code': 'unexpected_request'}), 500);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: TeacherResultsReviewScreen(
        schoolId: schoolId,
        currentUserId: teacherId,
        api: api,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Synthetic Learner'), findsOneWidget);
    expect(find.text('Your draft'), findsOneWidget);

    await tester.tap(find.text('Synthetic Learner'));
    await tester.pumpAndSettle();
    expect(find.text('Edit result draft'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(4));

    await tester.enterText(find.byType(TextField).at(0), 'End of term exam');
    await tester.enterText(find.byType(TextField).at(1), '18');
    await tester.enterText(find.byType(TextField).at(2), '20');
    await tester.enterText(find.byType(TextField).at(3), 'Very good progress');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();

    expect(patchRequests, 1);
    expect(find.text('Result published.'), findsOneWidget);
    expect(find.text('Published'), findsWidgets);
    expect(find.text('Your draft'), findsNothing);
    expect(tester.takeException(), isNull);
    api.close();
  });

  testWidgets('teacher cannot publish a draft with a score above the maximum',
      (tester) async {
    var patchRequests = 0;
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'test-teacher-token',
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(jsonEncode({'items': [_result(published: false)]}), 200);
        }
        if (request.method == 'PATCH') patchRequests++;
        return http.Response('{}', 500);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: TeacherResultsReviewScreen(
        schoolId: schoolId,
        currentUserId: teacherId,
        api: api,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Synthetic Learner'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(1), '21');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Enter a valid assessment name'), findsOneWidget);
    expect(patchRequests, 0);
    expect(tester.takeException(), isNull);
    api.close();
  });
}
