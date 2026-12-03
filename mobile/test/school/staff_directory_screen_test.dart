import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/school/staff_directory_screen.dart';

void main() {
  const schoolId = '10000000-0000-4000-8000-000000000001';

  testWidgets('shows teaching and non-teaching staff with separate status labels', (tester) async {
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        return http.Response(jsonEncode({
          'items': [
            {
              'id': '10000000-0000-4000-8000-000000000002',
              'displayName': 'Teacher One',
              'role': 'teacher',
              'staffNumber': 'T-001',
              'employmentStatus': 'active',
              'membershipStatus': 'active',
              'accountActive': true,
            },
            {
              'id': '10000000-0000-4000-8000-000000000003',
              'displayName': 'Former Staff',
              'role': 'staff',
              'staffNumber': 'S-004',
              'employmentStatus': 'left',
              'membershipStatus': 'suspended',
              'accountActive': false,
            },
          ],
        }), 200);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: StaffDirectoryScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Teacher One'), findsOneWidget);
    expect(find.text('Former Staff'), findsOneWidget);
    expect(find.textContaining('Teacher · Staff no. T-001'), findsOneWidget);
    expect(find.textContaining('Employment: Active · School access: Active · Sign-in enabled'), findsOneWidget);
    expect(find.textContaining('Employment: Left · School access: Suspended · Sign-in disabled'), findsOneWidget);
    expect(find.byTooltip('Change employment status'), findsNWidgets(2));
    api.close();
  });

  testWidgets('confirms employment changes without changing school access or sign-in', (tester) async {
    var employmentStatus = 'active';
    var patchCalls = 0;
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(jsonEncode({
            'items': [
              {
                'id': '10000000-0000-4000-8000-000000000002',
                'displayName': 'Teacher One',
                'role': 'teacher',
                'staffNumber': 'T-001',
                'employmentStatus': employmentStatus,
                'membershipStatus': 'active',
                'accountActive': true,
              },
            ],
          }), 200);
        }
        expect(request.method, 'PATCH');
        expect(
          request.url.path,
          '/v1/schools/10000000-0000-4000-8000-000000000001/staff/10000000-0000-4000-8000-000000000002/employment-status',
        );
        expect(jsonDecode(request.body), {'status': 'suspended'});
        employmentStatus = 'suspended';
        patchCalls += 1;
        return http.Response(jsonEncode({
          'staffUserId': '10000000-0000-4000-8000-000000000002',
          'staffProfileId': '30000000-0000-4000-8000-000000000003',
          'employmentStatus': 'suspended',
          'previousStatus': 'active',
          'changed': true,
        }), 200);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: StaffDirectoryScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Change employment status'));
    await tester.pumpAndSettle();
    expect(find.text('Suspend employment'), findsOneWidget);

    await tester.tap(find.text('Suspend employment'));
    await tester.pumpAndSettle();
    expect(find.text('Change employment status?'), findsOneWidget);
    expect(find.textContaining('does not suspend or revoke school access'), findsOneWidget);

    await tester.tap(find.text('Confirm change'));
    await tester.pumpAndSettle();

    expect(patchCalls, 1);
    expect(
      find.textContaining(
        'Employment: Suspended · School access: Active · Sign-in enabled',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Employment status updated. School access and sign-in were not changed.'),
      findsOneWidget,
    );
    api.close();
  });

  testWidgets('shows a clear empty state when there are no staff profiles', (tester) async {
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((_) async => http.Response(jsonEncode({'items': []}), 200)),
    );

    await tester.pumpWidget(MaterialApp(
      home: StaffDirectoryScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();

    expect(find.text('No staff records have been added yet.'), findsOneWidget);
    api.close();
  });
}
