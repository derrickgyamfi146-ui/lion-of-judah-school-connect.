import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/auth/secure_auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/session_token_store.dart';

void main() {
  group('SecureAuthRepository', () {
    test('stores provider tokens before loading server-authorized account',
        () async {
      final storage = _MemorySecureStorage();
      final tokenStore = SecureSessionTokenStore(storage);
      final provider = _FakeIdentityProvider();
      final httpClient = _AccountApiClient();
      final api = createSecureSchoolApiClient(
        baseUri: Uri.parse('https://school.example.test'),
        tokenStore: tokenStore,
        client: httpClient,
      );
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: api,
      );

      final account = await repository.signIn(
        identifier: 'admin@example.test',
        password: 'test-only-password',
      );

      expect(account.user.id, 'user-1');
      expect(account.activeMembership?.schoolId, 'school-1');
      expect(httpClient.authorizationHeader, 'Bearer access-1');
      expect((await tokenStore.read())?.refreshToken, 'refresh-1');
    });

    test('rotates stored tokens before revalidating account context',
        () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      await tokenStore.write(const SessionTokens(
        accessToken: 'old-access',
        refreshToken: 'old-refresh',
      ));
      final provider = _FakeIdentityProvider()
        ..refreshedTokens = const SessionTokens(
          accessToken: 'new-access',
          refreshToken: 'new-refresh',
        );
      final httpClient = _AccountApiClient();
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: createSecureSchoolApiClient(
          baseUri: Uri.parse('https://school.example.test'),
          tokenStore: tokenStore,
          client: httpClient,
        ),
      );

      await repository.refreshAccountContext();

      expect(provider.refreshedFrom?.refreshToken, 'old-refresh');
      expect(httpClient.authorizationHeader, 'Bearer new-access');
      expect((await tokenStore.read())?.refreshToken, 'new-refresh');
    });

    test('clears local tokens even when provider sign-out fails', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      await tokenStore.write(const SessionTokens(
        accessToken: 'access',
        refreshToken: 'refresh',
      ));
      final provider = _FakeIdentityProvider()
        ..signOutError = StateError('provider unavailable');
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: createSecureSchoolApiClient(
          baseUri: Uri.parse('https://school.example.test'),
          tokenStore: tokenStore,
          client: _AccountApiClient(),
        ),
      );

      await expectLater(repository.signOut(), throwsStateError);
      expect(await tokenStore.read(), isNull);
    });

    test('requires sign-in when no saved token pair exists', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      final provider = _FakeIdentityProvider();
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: createSecureSchoolApiClient(
          baseUri: Uri.parse('https://school.example.test'),
          tokenStore: tokenStore,
          client: _AccountApiClient(),
        ),
      );

      await expectLater(
        repository.refreshAccountContext(),
        throwsA(
          isA<AuthFailure>().having(
            (error) => error.code,
            'code',
            AuthFailureCode.sessionExpired,
          ),
        ),
      );
      expect(provider.refreshCalls, 0);
    });
  });
}

class _FakeIdentityProvider implements IdentityProviderSessionClient {
  SessionTokens refreshedTokens = const SessionTokens(
    accessToken: 'access-1',
    refreshToken: 'refresh-1',
  );
  SessionTokens? refreshedFrom;
  Object? signOutError;
  int refreshCalls = 0;

  @override
  Future<SessionTokens> signIn({
    required String identifier,
    required String password,
  }) async =>
      refreshedTokens;

  @override
  Future<SessionTokens> refresh(SessionTokens currentTokens) async {
    refreshCalls++;
    refreshedFrom = currentTokens;
    return refreshedTokens;
  }

  @override
  Future<void> signOut(SessionTokens? currentTokens) async {
    final error = signOutError;
    if (error != null) throw error;
  }
}

class _MemorySecureStorage implements SecureKeyValueStorage {
  final values = <String, String>{};

  @override
  Future<String?> read({required String key}) async => values[key];

  @override
  Future<void> write({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> delete({required String key}) async {
    values.remove(key);
  }
}

class _AccountApiClient extends http.BaseClient {
  String? authorizationHeader;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    authorizationHeader = request.headers['authorization'];
    final body = jsonEncode({
      'user': {
        'id': 'user-1',
        'display_name': 'School Administrator',
        'account_active': true,
      },
      'memberships': [
        {
          'id': 'membership-1',
          'school_id': 'school-1',
          'school_name': 'Lion of Judah International School',
          'role': 'school_admin',
          'status': 'active',
        },
      ],
    });
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}
