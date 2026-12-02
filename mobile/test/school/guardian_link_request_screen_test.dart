import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/school/guardian_link_request_screen.dart';

const schoolId = '10000000-0000-4000-8000-000000000001';

void main() {
  testWidgets('parent can submit a child-link request and sees pending status', (tester) async {
    var posted = false;
    var listCalls = 0;
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'parent-token',
      client: MockClient((request) async {
        if (request.method == 'GET') {
          listCalls++;
          return http.Response(jsonEncode({'items': posted ? [
            {
              'requestId': '20000000-0000-4000-8000-000000000001',
              'admissionNumber': 'LOJ-001',
              'learnerName': 'Ama Mensah',
              'status': 'pending',
            },
          ] : []}), 200);
        }
        expect(request.method, 'POST');
        expect(request.headers['authorization'], 'Bearer parent-token');
        expect(jsonDecode(request.body), {
          'admissionNumber': 'LOJ-001',
          'learnerName': 'Ama Mensah',
        });
        posted = true;
        return http.Response(jsonEncode({
          'message': 'Your request has been sent to the school for checking.',
        }), 201);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: GuardianLinkRequestScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();
    expect(find.text('You have not sent any child-link requests yet.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), ' LOJ-001 ');
    await tester.enterText(find.byType(TextFormField).at(1), 'Ama Mensah');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();

    expect(posted, isTrue);
    expect(listCalls, 2);
    expect(find.text('Request received'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Ama Mensah'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Ama Mensah'), findsOneWidget);
    expect(find.text('Waiting for school'), findsOneWidget);
    api.close();
  });

  testWidgets('shows a helpful error when request history cannot load', (tester) async {
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'parent-token',
      client: MockClient((request) async =>
        http.Response(jsonEncode({'code': 'unavailable'}), 503)),
    );
    await tester.pumpWidget(MaterialApp(
      home: GuardianLinkRequestScreen(schoolId: schoolId, api: api),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not load your requests'), findsOneWidget);
    api.close();
  });
}