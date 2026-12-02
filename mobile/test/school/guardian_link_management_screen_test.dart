import 'dart:convert';

// This test uses MaterialApp; keep compatibility with Flutter SDKs where the
// material.dart umbrella library is marked deprecated.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/school/guardian_link_management_screen.dart';

const schoolId = '10000000-0000-4000-8000-000000000001';
const linkId = '20000000-0000-4000-8000-000000000001';
const guardianId = '30000000-0000-4000-8000-000000000001';
const studentId = '40000000-0000-4000-8000-000000000001';

SchoolApiClient _api(http.Client client) => SchoolApiClient(
  baseUri: Uri.parse('https://api.school.example'),
  accessTokenProvider: () async => 'admin-token',
  client: client,
);

void main() {
  testWidgets('loads existing guardian and student choices and creates pending link', (tester) async {
    var created = false;
    final api = _api(MockClient((request) async {
      if (request.method == 'GET' && request.url.path.endsWith('/guardians/directory')) {
        return http.Response(jsonEncode({'items': [
          {'id': guardianId, 'displayName': 'Parent One'},
        ]}), 200);
      }
      if (request.method == 'GET' && request.url.path.endsWith('/students')) {
        return http.Response(jsonEncode({'items': [
          {'id': studentId, 'schoolId': schoolId, 'admissionNumber': 'LOJ-001',
           'displayName': 'Student One', 'classId': null, 'studentStatus': 'active'},
        ], 'nextCursor': null}), 200);
      }
      if (request.method == 'GET' && request.url.path.endsWith('/guardians/links')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.method == 'GET' && request.url.path.endsWith('/guardians/link-requests')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.method == 'POST' && request.url.path.endsWith('/guardians/links')) {
        expect(jsonDecode(request.body), {'guardianUserId': guardianId, 'studentId': studentId});
        created = true;
        return http.Response(jsonEncode({'id': linkId, 'status': 'pending'}), 201);
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    }));

    await tester.pumpWidget(MaterialApp(
      home: GuardianLinkManagementScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Guardian account'), findsOneWidget);
    expect(find.text('Student'), findsOneWidget);
    await tester.tap(find.text('Guardian account'));
    await tester.pumpAndSettle();
    expect(find.text('Parent One'), findsOneWidget);
    await tester.tap(find.text('Parent One').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Student'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Student One'), findsOneWidget);
    await tester.tap(find.textContaining('Student One').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create pending link'));
    await tester.pumpAndSettle();
    expect(find.text('Create guardian link?'), findsOneWidget);
    expect(created, isFalse);
    await tester.tap(find.text('Create pending link').last);
    await tester.pumpAndSettle();
    expect(created, isTrue);
    expect(find.text('Pending guardian link created.'), findsOneWidget);
    api.close();
  });

  testWidgets('shows pending guardian and student IDs with review actions', (tester) async {
    final api = _api(MockClient((request) async {
      if (request.url.path.endsWith('/guardians/directory')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.url.path.endsWith('/students')) {
        return http.Response(jsonEncode({'items': [], 'nextCursor': null}), 200);
      }
      if (request.url.path.endsWith('/guardians/link-requests')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      return http.Response(jsonEncode({'items': [
        {'linkId': linkId, 'guardianUserId': guardianId, 'studentId': studentId, 'status': 'pending'},
      ]}), 200);
    }));

    await tester.pumpWidget(MaterialApp(
      home: GuardianLinkManagementScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Guardian verification'), findsOneWidget);
    expect(find.text('Guardian ID: $guardianId'), findsOneWidget);
    expect(find.text('Student ID: $studentId'), findsOneWidget);
    expect(find.text('Verify'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);
    api.close();
  });

  testWidgets('requires explicit confirmation before verifying a link', (tester) async {
    var decisionSent = false;
    final api = _api(MockClient((request) async {
      if (request.method == 'GET' && request.url.path.endsWith('/guardians/directory')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.method == 'GET' && request.url.path.endsWith('/students')) {
        return http.Response(jsonEncode({'items': [], 'nextCursor': null}), 200);
      }
      if (request.method == 'GET' && request.url.path.endsWith('/guardians/link-requests')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.method == 'GET') {
        return http.Response(jsonEncode({'items': [
          {'linkId': linkId, 'guardianUserId': guardianId, 'studentId': studentId, 'status': 'pending'},
        ]}), 200);
      }
      expect(request.method, 'PATCH');
      expect(jsonDecode(request.body), {'decision': 'verified'});
      decisionSent = true;
      return http.Response(jsonEncode({'id': linkId, 'status': 'verified'}), 200);
    }));

    await tester.pumpWidget(MaterialApp(
      home: GuardianLinkManagementScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify').last);
    await tester.pumpAndSettle();
    expect(find.text('Verify guardian link?'), findsOneWidget);
    expect(decisionSent, isFalse);
    await tester.tap(find.text('Verify').last);
    await tester.pumpAndSettle();
    expect(decisionSent, isTrue);
    expect(find.text('Guardian link verified.'), findsOneWidget);
    api.close();
  });

  testWidgets('shows a clear empty state when no requests are pending', (tester) async {
    final api = _api(MockClient((request) async {
      if (request.url.path.endsWith('/guardians/directory')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.url.path.endsWith('/students')) {
        return http.Response(jsonEncode({'items': [], 'nextCursor': null}), 200);
      }
      return http.Response(jsonEncode({'items': []}), 200);
    }));

    await tester.pumpWidget(MaterialApp(
      home: GuardianLinkManagementScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();
    expect(find.text('There are no pending guardian requests.'), findsOneWidget);
    api.close();
  });

  testWidgets('school administrator can review a parent-submitted child link', (tester) async {
    var approved = false;
    var requestLoads = 0;
    final api = _api(MockClient((request) async {
      if (request.url.path.endsWith('/guardians/directory')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.url.path.endsWith('/students')) {
        return http.Response(jsonEncode({'items': [], 'nextCursor': null}), 200);
      }
      if (request.url.path.endsWith('/guardians/links')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.url.path.endsWith('/guardians/link-requests') && request.method == 'GET') {
        requestLoads++;
        return http.Response(jsonEncode({'items': approved ? [] : [
          {
            'requestId': linkId,
            'guardianUserId': guardianId,
            'guardianName': 'Parent One',
            'admissionNumber': 'LOJ-001',
            'learnerName': 'Ama Mensah',
            'status': 'pending',
          },
        ]}), 200);
      }
      if (request.method == 'PATCH' && request.url.path.endsWith('/guardians/link-requests/$linkId')) {
        expect(jsonDecode(request.body), {'decision': 'verified'});
        approved = true;
        return http.Response(jsonEncode({'requestId': linkId, 'status': 'verified'}), 200);
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    }));

    await tester.pumpWidget(MaterialApp(
      home: GuardianLinkManagementScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Parent One'), findsOneWidget);
    expect(find.text('Child: Ama Mensah'), findsOneWidget);
    expect(find.text('Admission number: LOJ-001'), findsOneWidget);
    await tester.tap(find.text('Approve link'));
    await tester.pumpAndSettle();
    expect(find.text('Approve parent request?'), findsOneWidget);
    expect(approved, isFalse);
    await tester.tap(find.text('Approve link').last);
    await tester.pumpAndSettle();
    expect(approved, isTrue);
    expect(find.text('Parent-child link approved.'), findsOneWidget);
    expect(requestLoads, 2);
    api.close();
  });

}
