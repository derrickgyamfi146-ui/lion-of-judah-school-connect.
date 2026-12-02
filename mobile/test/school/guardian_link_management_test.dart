import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';

const schoolId = '10000000-0000-4000-8000-000000000001';
const linkId = '20000000-0000-4000-8000-000000000001';

void main() {
  test('loads only pending guardian links for the selected school', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/schools/$schoolId/guardians/links');
        expect(request.headers['authorization'], 'Bearer admin-token');
        return http.Response(jsonEncode({
          'items': [
            {
              'linkId': linkId,
              'guardianUserId': '30000000-0000-4000-8000-000000000001',
              'studentId': '40000000-0000-4000-8000-000000000001',
              'status': 'pending',
            },
          ],
        }), 200);
      }),
    );

    final links = await client.fetchPendingGuardianLinks(schoolId);
    expect(links, hasLength(1));
    expect(links.single['linkId'], linkId);
    expect(links.single['status'], 'pending');
    client.close();
  });

  test('rejects non-pending or malformed guardian-link records', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((_) async => http.Response(jsonEncode({
        'items': [
          {
            'linkId': linkId,
            'guardianUserId': 'guardian',
            'studentId': 'student',
            'status': 'verified',
          },
        ],
      }), 200)),
    );

    await expectLater(
      client.fetchPendingGuardianLinks(schoolId),
      throwsA(isA<SchoolApiException>()),
    );
    client.close();
  });

  test('sends an explicit guardian verification decision to the school-scoped endpoint', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(
          request.url.path,
          '/v1/schools/$schoolId/guardians/links/$linkId',
        );
        expect(request.headers['authorization'], 'Bearer admin-token');
        expect(jsonDecode(request.body), {'decision': 'verified'});
        return http.Response(jsonEncode({'id': linkId, 'status': 'verified'}), 200);
      }),
    );

    final result = await client.decideGuardianLink(
      schoolId: schoolId,
      linkId: linkId,
      decision: 'verified',
    );
    expect(result['status'], 'verified');
    client.close();
  });

  test('does not send unsupported guardian-link decisions', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
      client: MockClient((_) async => http.Response('{}', 200)),
    );

    expect(
      () => client.decideGuardianLink(
        schoolId: schoolId,
        linkId: linkId,
        decision: 'pending',
      ),
      throwsArgumentError,
    );
    client.close();
  });
}
