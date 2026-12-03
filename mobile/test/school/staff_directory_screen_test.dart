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
    expect(find.byType(PopupMenuButton<String>), findsNothing);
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
