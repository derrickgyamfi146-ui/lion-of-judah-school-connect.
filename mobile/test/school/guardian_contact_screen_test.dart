import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/school/guardian_contact_screen.dart';

void main() {
  testWidgets('guardian contact instructions keep English and Twi sentences separated', (tester) async {
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'guardian-token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        return http.Response(jsonEncode({'items': []}), 200);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: GuardianContactScreen(
        schoolId: '10000000-0000-4000-8000-000000000001',
        api: api,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('SMS. Sukuu no'), findsOneWidget);
    expect(find.textContaining('SMS.Sukuu no'), findsNothing);
  });
}
