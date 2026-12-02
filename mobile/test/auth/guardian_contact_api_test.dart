import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';

void main() {
  const schoolId = '10000000-0000-4000-8000-000000000001';
  const requestId = '20000000-0000-4000-8000-000000000001';

  test('guardian can create an in-app school contact request', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'guardian-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/schools/$schoolId/contact-requests');
        expect(request.headers['authorization'], 'Bearer guardian-token');
        expect(jsonDecode(request.body), {
          'subject': 'Fees',
          'message': 'Please explain the balance.',
        });
        return http.Response(jsonEncode({'requestId': requestId, 'status': 'open'}), 201);
      }),
    );

    final result = await client.createGuardianContactRequest(
      schoolId: schoolId,
      subject: 'Fees',
      message: 'Please explain the balance.',
    );
    expect(result['status'], 'open');
  });

  test('guardian contact history validates returned items', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'guardian-token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        return http.Response(jsonEncode({
          'items': [{
            'requestId': requestId,
            'subject': 'Fees',
            'message': 'Question',
            'status': 'open',
            'createdAt': '2026-12-02T10:00:00Z',
          }],
        }), 200);
      }),
    );

    final items = await client.fetchGuardianContactRequests(schoolId);
    expect(items.single['subject'], 'Fees');
  });

  test('school administrator reply is sent through authenticated PATCH', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/v1/schools/$schoolId/contact-requests/$requestId');
        expect(request.headers['authorization'], 'Bearer admin-token');
        expect(jsonDecode(request.body), {
          'staffReply': 'Please visit the office.',
          'status': 'responded',
        });
        return http.Response(jsonEncode({'requestId': requestId, 'status': 'responded'}), 200);
      }),
    );

    final result = await client.replyToGuardianContactRequest(
      schoolId: schoolId,
      requestId: requestId,
      staffReply: 'Please visit the office.',
    );
    expect(result['status'], 'responded');
  });
}
