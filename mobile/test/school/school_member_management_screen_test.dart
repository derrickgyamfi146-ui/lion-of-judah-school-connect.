import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/school/school_member_management_screen.dart';

void main() {
  const schoolId = '10000000-0000-4000-8000-000000000001';
  const currentUserId = '10000000-0000-4000-8000-000000000011';
  const teacherId = '20000000-0000-4000-8000-000000000002';

  testWidgets('administrator can suspend a member after confirmation', (tester) async {
    var getCount = 0;
    var patchCount = 0;
    final api = SchoolApiClient(baseUri: Uri.parse('https://api.school.example'), accessTokenProvider: () async => 'admin-token', client: MockClient((request) async {
      if (request.method == 'GET' && request.url.path.endsWith('/member-invitations')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      if (request.method == 'GET') {
        getCount++;
        return http.Response(jsonEncode({'items': [
          {'id': teacherId, 'displayName': 'Synthetic Teacher', 'role': 'teacher', 'status': getCount == 1 ? 'active' : 'suspended', 'accountActive': true},
          {'id': currentUserId, 'displayName': 'School Administrator', 'role': 'school_admin', 'status': 'active', 'accountActive': true},
        ]}), 200);
      }
      if (request.method == 'PATCH') {
        patchCount++;
        expect(jsonDecode(request.body), {'status': 'suspended'});
        return http.Response(jsonEncode({'status': 'suspended', 'changed': true}), 200);
      }
      return http.Response('{}', 405);
    }));
    await tester.pumpWidget(MaterialApp(home: SchoolMemberManagementScreen(schoolId: schoolId, currentUserId: currentUserId, api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic Teacher'), findsOneWidget);
    expect(find.textContaining('Teacher · Active'), findsOneWidget);
    expect(find.byTooltip('Manage school access'), findsOneWidget);
    await tester.tap(find.byTooltip('Manage school access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suspend access').last);
    await tester.pumpAndSettle();
    expect(find.text('Suspend school access?'), findsOneWidget);
    await tester.tap(find.text('Suspend access').last);
    await tester.pumpAndSettle();
    expect(patchCount, 1);
    expect(getCount, 2);
    expect(find.textContaining('Teacher · Suspended'), findsOneWidget);
    api.close();
  });

  testWidgets('administrator creates a one-time guardian invitation inside the app', (tester) async {
    var invitationCreated = false;
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        if (request.method == 'GET' && request.url.path.endsWith('/member-invitations')) {
          return http.Response(jsonEncode({'items': []}), 200);
        }
        if (request.method == 'GET') {
          return http.Response(jsonEncode({'items': [
            {'id': currentUserId, 'displayName': 'School Administrator', 'role': 'school_admin', 'status': 'active', 'accountActive': true},
          ]}), 200);
        }
        if (request.method == 'POST') {
          invitationCreated = true;
          expect(request.url.path, '/v1/schools/$schoolId/member-invitations');
          expect(jsonDecode(request.body), {
            'displayName': 'Approved Parent',
            'role': 'guardian',
          });
          return http.Response(jsonEncode({
            'invitationId': '30000000-0000-4000-8000-000000000003',
            'displayName': 'Approved Parent',
            'role': 'guardian',
            'code': 'p'.padRight(43, 'p'),
            'expiresAt': '2026-12-11T12:00:00.000Z',
            'oneTimeCode': true,
          }), 201);
        }
        return http.Response('{}', 405);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: SchoolMemberManagementScreen(
        schoolId: schoolId,
        currentUserId: currentUserId,
        api: api,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Invite parent, teacher or staff'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Approved Parent');
    await tester.ensureVisible(find.text('Create invitation'));
    await tester.tap(find.text('Create invitation'));
    await tester.pumpAndSettle();

    expect(invitationCreated, isTrue);
    expect(find.text('Invitation created'), findsOneWidget);
    expect(find.byKey(const Key('school-member-invitation-code')), findsOneWidget);
    expect(find.textContaining('expires in seven days'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    api.close();
  });

  testWidgets('does not offer actions for own or revoked membership', (tester) async {
    final api = SchoolApiClient(baseUri: Uri.parse('https://api.school.example'), accessTokenProvider: () async => 'admin-token', client: MockClient((request) async {
      if (request.url.path.endsWith('/member-invitations')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      return http.Response(jsonEncode({'items': [
        {'id': currentUserId, 'displayName': 'School Administrator', 'role': 'school_admin', 'status': 'active', 'accountActive': true},
        {'id': teacherId, 'displayName': 'Former Teacher', 'role': 'teacher', 'status': 'revoked', 'accountActive': true},
      ]}), 200);
    }));
    await tester.pumpWidget(MaterialApp(home: SchoolMemberManagementScreen(schoolId: schoolId, currentUserId: currentUserId, api: api)));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Manage school access'), findsNothing);
    expect(find.textContaining('Teacher · Revoked'), findsOneWidget);
    api.close();
  });
}
