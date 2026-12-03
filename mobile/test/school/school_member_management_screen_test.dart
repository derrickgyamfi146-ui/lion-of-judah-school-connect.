import 'dart:convert';

import 'package:flutter/material_ui.dart';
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
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        if (request.method == 'GET') {
          getCount++;
          return http.Response(jsonEncode({
            'items': [
              {
                'id': teacherId,
                'displayName': 'Synthetic Teacher',
                'role': 'teacher',
                'status': getCount == 1 ? 'active' : 'suspended',
                'accountActive': true,
              },
              {
                'id': currentUserId,
                'displayName': 'School Administrator',
                'role': 'school_admin',
                'status': 'active',
                'accountActive': true,
              },
            ],
          }), 200);
        }
        if (request.method == 'PATCH') {
          patchCount++;
          expect(jsonDecode(request.body), {'status': 'suspended'});
          return http.Response(jsonEncode({'status': 'suspended', 'changed': true}), 200);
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

  testWidgets('does not offer actions for own or revoked membership', (tester) async {
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((_) async => http.Response(jsonEncode({
        'items': [
          {
            'id': currentUserId,
            'displayName': 'School Administrator',
            'role': 'school_admin',
            'status': 'active',
            'accountActive': true,
          },
          {
            'id': teacherId,
            'displayName': 'Former Teacher',
            'role': 'teacher',
            'status': 'revoked',
            'accountActive': true,
          },
        ],
      }), 200)),
    );
    await tester.pumpWidget(MaterialApp(
      home: SchoolMemberManagementScreen(
        schoolId: schoolId,
        currentUserId: currentUserId,
        api: api,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Manage school access'), findsNothing);
    expect(find.textContaining('Teacher · Revoked'), findsOneWidget);
    api.close();
  });
}
