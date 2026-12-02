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
  testWidgets('shows pending guardian and student IDs with review actions',
      (tester) async {
    final api = _api(MockClient((request) async => http.Response(
          jsonEncode({
            'items': [
              {
                'linkId': linkId,
                'guardianUserId': guardianId,
                'studentId': studentId,
                'status': 'pending',
              },
            ],
          }),
          200,
        )));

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

  testWidgets('requires explicit confirmation before verifying a link',
      (tester) async {
    var decisionSent = false;
    final api = _api(MockClient((request) async {
      if (request.method == 'GET') {
        return http.Response(jsonEncode({
          'items': [
            {
              'linkId': linkId,
              'guardianUserId': guardianId,
              'studentId': studentId,
              'status': 'pending',
            },
          ],
        }), 200);
      }
      expect(request.method, 'PATCH');
      expect(request.url.path, '/v1/schools/$schoolId/guardians/links/$linkId');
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

  testWidgets('shows a clear empty state when no requests are pending',
      (tester) async {
    final api = _api(MockClient((_) async =>
        http.Response(jsonEncode({'items': []}), 200)));

    await tester.pumpWidget(MaterialApp(
      home: GuardianLinkManagementScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();

    expect(find.text('There are no pending guardian requests.'), findsOneWidget);
    api.close();
  });
}
