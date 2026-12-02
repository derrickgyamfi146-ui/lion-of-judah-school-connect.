import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';

void main() {
  const responseBody = {
    'user': {
      'id': '10000000-0000-4000-8000-000000000011',
      'display_name': 'School Administrator',
      'account_active': true,
    },
    'memberships': [
      {
        'id': '10000000-0000-4000-8000-000000000021',
        'school_id': '10000000-0000-4000-8000-000000000001',
        'school_name': 'Lion of Judah International School',
        'role': 'school_admin',
        'status': 'active',
      },
    ],
  };

  test('loads account context using a bearer token', () async {
    var requested = false;
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'short-lived-token',
      client: MockClient((request) async {
        requested = true;
        expect(request.url.path, '/v1/me');
        expect(request.headers['authorization'], 'Bearer short-lived-token');
        return http.Response(jsonEncode(responseBody), 200);
      }),
    );

    final account = await client.fetchAccountContext();

    expect(requested, isTrue);
    expect(account.user.displayName, 'School Administrator');
    expect(account.activeMembership?.schoolName, 'Lion of Judah International School');
    expect(account.activeMembership?.role.name, 'schoolAdmin');
    expect(account.canEnterSchoolApp, isTrue);
    client.close();
  });

  test('maps guardian role returned by the API', () async {
    final guardianBody = <String, Object?>{
      'user': <String, Object?>{
        'id': '10000000-0000-4000-8000-000000000011',
        'display_name': 'Parent',
        'account_active': true,
      },
      'memberships': <Map<String, Object?>>[
        {
          'id': '10000000-0000-4000-8000-000000000021',
          'school_id': '10000000-0000-4000-8000-000000000001',
          'school_name': 'Lion of Judah International School',
          'role': 'guardian',
          'status': 'active',
        },
      ],
    };
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'token',
      client: MockClient((_) async => http.Response(jsonEncode(guardianBody), 200)),
    );

    final account = await client.fetchAccountContext();
    expect(account.activeMembership?.role.name, 'parentGuardian');
    client.close();
  });

  test('rejects non-HTTPS API endpoints', () {
    expect(
      () => SchoolApiClient(
        baseUri: Uri.parse('http://api.school.example'),
        accessTokenProvider: () async => 'token',
      ),
      throwsArgumentError,
    );
  });

  test('does not accept an empty access token', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => ' ',
      client: MockClient((_) async => http.Response('{}', 200)),
    );

    await expectLater(
      client.fetchAccountContext(),
      throwsA(isA<SchoolApiException>()),
    );
    client.close();
  });

  test('does not expose server response text on authentication failure', () async {
    final client = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'expired-token',
      client: MockClient((_) async => http.Response(
        jsonEncode({'code': 'AUTHENTICATION_REQUIRED', 'secret': 'do-not-show'}),
        401,
      )),
    );

    await expectLater(
      client.fetchAccountContext(),
      throwsA(
        isA<SchoolApiException>()
            .having((error) => error.statusCode, 'statusCode', 401)
            .having((error) => error.message, 'message', contains('session has expired'))
            .having((error) => error.toString(), 'safe message', isNot(contains('do-not-show'))),
      ),
    );
    client.close();
  });
}
