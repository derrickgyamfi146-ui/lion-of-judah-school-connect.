import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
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

    test('redeems an admin activation code before loading the school account', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      final provider = _FakeIdentityProvider();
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

      final account = await repository.signIn(
        identifier: 'admin@example.test',
        password: 'test-only-password',
        administratorActivationCode: 'c'.padRight(43, 'c'),
      );

      expect(account.activeMembership?.role.name, 'schoolAdmin');
      expect(httpClient.requestPaths, [
        '/v1/admin/activation/redeem',
        '/v1/me',
      ]);
    });

    test('clears tokens when the administrator activation code is rejected', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      final provider = _FakeIdentityProvider();
      final httpClient = _AccountApiClient(activationStatusCode: 403);
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: createSecureSchoolApiClient(
          baseUri: Uri.parse('https://school.example.test'),
          tokenStore: tokenStore,
          client: httpClient,
        ),
      );

      await expectLater(
        repository.signIn(
          identifier: 'admin@example.test',
          password: 'test-only-password',
          administratorActivationCode: 'd'.padRight(43, 'd'),
        ),
        throwsA(isA<AuthFailure>().having(
          (error) => error.code,
          'code',
          AuthFailureCode.membershipUnavailable,
        )),
      );
      expect(await tokenStore.read(), isNull);
      expect(httpClient.requestPaths, ['/v1/admin/activation/redeem']);
    });

    test('clears tokens when Firebase identity has no active school membership', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      final provider = _FakeIdentityProvider();
      final httpClient = _AccountApiClient(emptyMemberships: true);
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: createSecureSchoolApiClient(
          baseUri: Uri.parse('https://school.example.test'),
          tokenStore: tokenStore,
          client: httpClient,
        ),
      );

      await expectLater(
        repository.signIn(
          identifier: 'pending-admin@example.test',
          password: 'test-only-password',
        ),
        throwsA(isA<AuthFailure>().having(
          (error) => error.code,
          'code',
          AuthFailureCode.membershipUnavailable,
        )),
      );
      expect(await tokenStore.read(), isNull);
      expect(httpClient.requestPaths, ['/v1/me']);
    });

    test('creates an invited Firebase account without granting a school role yet', () async {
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

      await repository.startMemberInvitationRegistration(
        email: 'guardian@example.test',
        password: 'strong-test-password',
      );

      expect(provider.createAccountCalls, 1);
      expect((await tokenStore.read())?.accessToken, 'access-1');
    });

    test('requires verified email before one-time invitation redemption', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      final provider = _FakeIdentityProvider()
        ..verifiedEmailError = const AuthFailure(
          AuthFailureCode.emailNotVerified,
          'Verify email first.',
        );
      final client = _AccountApiClient();
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: createSecureSchoolApiClient(
          baseUri: Uri.parse('https://school.example.test'),
          tokenStore: tokenStore,
          client: client,
        ),
      );
      await repository.startMemberInvitationRegistration(
        email: 'guardian@example.test',
        password: 'strong-test-password',
      );

      await expectLater(
        repository.completeMemberInvitationRegistration(
          invitationCode: 'e'.padRight(43, 'e'),
        ),
        throwsA(isA<AuthFailure>().having(
          (error) => error.code,
          'code',
          AuthFailureCode.emailNotVerified,
        )),
      );

      expect(client.requestPaths, isEmpty);
      expect((await tokenStore.read())?.accessToken, 'access-1');
    });

    test('redeems an invitation before loading newly granted membership', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      final provider = _FakeIdentityProvider();
      final client = _AccountApiClient();
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: createSecureSchoolApiClient(
          baseUri: Uri.parse('https://school.example.test'),
          tokenStore: tokenStore,
          client: client,
        ),
      );

      await repository.startMemberInvitationRegistration(
        email: 'guardian@example.test',
        password: 'strong-test-password',
      );
      final account = await repository.completeMemberInvitationRegistration(
        invitationCode: 'f'.padRight(43, 'f'),
      );

      expect(account.canEnterSchoolApp, isTrue);
      expect(client.requestPaths, [
        '/v1/member-invitations/redeem',
        '/v1/me',
      ]);
    });

    test('supports an existing Firebase identity accepting a school invitation', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      final provider = _FakeIdentityProvider();
      final client = _AccountApiClient();
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: createSecureSchoolApiClient(
          baseUri: Uri.parse('https://school.example.test'),
          tokenStore: tokenStore,
          client: client,
        ),
      );

      await repository.startMemberInvitationSignIn(
        email: 'existing@example.test',
        password: 'strong-test-password',
      );
      final account = await repository.completeMemberInvitationRegistration(
        invitationCode: 'g'.padRight(43, 'g'),
      );

      expect(provider.invitationSignInCalls, 1);
      expect(account.canEnterSchoolApp, isTrue);
      expect(client.requestPaths, [
        '/v1/member-invitations/redeem',
        '/v1/me',
      ]);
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

    test('clears old tokens when a new sign-in fails', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      await tokenStore.write(const SessionTokens(
        accessToken: 'old-access',
        refreshToken: 'old-refresh',
      ));
      final provider = _FakeIdentityProvider()
        ..signInError = StateError('provider rejected sign-in');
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
        repository.signIn(identifier: 'user', password: 'wrong'),
        throwsStateError,
      );
      expect(await tokenStore.read(), isNull);
    });

    test('clears tokens when the school API rejects the access token', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      await tokenStore.write(const SessionTokens(
        accessToken: 'expired-access',
        refreshToken: 'refresh',
      ));
      final provider = _FakeIdentityProvider();
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: createSecureSchoolApiClient(
          baseUri: Uri.parse('https://school.example.test'),
          tokenStore: tokenStore,
          client: _AccountApiClient(statusCode: 401),
        ),
      );

      await expectLater(
        repository.refreshAccountContext(),
        throwsA(isA<AuthFailure>().having(
          (error) => error.code,
          'code',
          AuthFailureCode.sessionExpired,
        )),
      );
      expect(await tokenStore.read(), isNull);
    });

    test('preserves tokens after a temporary provider refresh failure', () async {
      final tokenStore = SecureSessionTokenStore(_MemorySecureStorage());
      await tokenStore.write(const SessionTokens(
        accessToken: 'current-access',
        refreshToken: 'current-refresh',
      ));
      final provider = _FakeIdentityProvider()
        ..refreshError = StateError('temporary network failure');
      final repository = SecureAuthRepository(
        identityProvider: provider,
        tokenStore: tokenStore,
        schoolApi: createSecureSchoolApiClient(
          baseUri: Uri.parse('https://school.example.test'),
          tokenStore: tokenStore,
          client: _AccountApiClient(),
        ),
      );

      await expectLater(repository.refreshAccountContext(), throwsStateError);
      expect((await tokenStore.read())?.accessToken, 'current-access');
      expect((await tokenStore.read())?.refreshToken, 'current-refresh');
    });

    test('attempts local token cleanup if secure storage read fails on logout',
        () async {
      final storage = _FailingReadStorage();
      final tokenStore = SecureSessionTokenStore(storage);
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

      await expectLater(repository.signOut(), throwsStateError);
      expect(storage.deletedKeys, hasLength(2));
      expect(provider.signOutCalls, 0);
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
  Object? signInError;
  Object? refreshError;
  Object? createAccountError;
  Object? verifiedEmailError;
  int createAccountCalls = 0;
  int invitationSignInCalls = 0;
  int refreshCalls = 0;
  int signOutCalls = 0;

  @override
  Future<SessionTokens> signIn({
    required String identifier,
    required String password,
  }) async {
    final error = signInError;
    if (error != null) throw error;
    return refreshedTokens;
  }

  @override
  Future<SessionTokens> createAccount({
    required String email,
    required String password,
  }) async {
    createAccountCalls++;
    final error = createAccountError;
    if (error != null) throw error;
    return refreshedTokens;
  }

  @override
  Future<SessionTokens> signInForInvitation({
    required String email,
    required String password,
  }) async {
    invitationSignInCalls++;
    return signIn(identifier: email, password: password);
  }

  @override
  Future<SessionTokens> refreshVerifiedEmailSession() async {
    final error = verifiedEmailError;
    if (error != null) throw error;
    return refreshedTokens;
  }

  @override
  Future<SessionTokens> refresh(SessionTokens currentTokens) async {
    refreshCalls++;
    refreshedFrom = currentTokens;
    final error = refreshError;
    if (error != null) throw error;
    return refreshedTokens;
  }

  @override
  Future<void> signOut(SessionTokens? currentTokens) async {
    signOutCalls++;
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
  _AccountApiClient({
    this.statusCode = 200,
    this.activationStatusCode = 200,
    this.emptyMemberships = false,
  });

  final int statusCode;
  final int activationStatusCode;
  final bool emptyMemberships;
  String? authorizationHeader;
  final requestPaths = <String>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    authorizationHeader = request.headers['authorization'];
    requestPaths.add(request.url.path);
    if (request.url.path == '/v1/member-invitations/redeem') {
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode({'accepted': true}))),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.url.path == '/v1/admin/activation/redeem') {
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(
          activationStatusCode == 200
              ? {'activated': true}
              : {'code': 'ADMIN_ACTIVATION_CODE_REJECTED'},
        ))),
        activationStatusCode,
        headers: {'content-type': 'application/json'},
      );
    }
    final body = jsonEncode({
      'user': {
        'id': 'user-1',
        'display_name': 'School Administrator',
        'account_active': true,
      },
      'memberships': emptyMemberships
          ? []
          : [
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
      statusCode,
      headers: {'content-type': 'application/json'},
    );
  }
}

class _FailingReadStorage implements SecureKeyValueStorage {
  final deletedKeys = <String>[];

  @override
  Future<String?> read({required String key}) async {
    throw StateError('secure storage unavailable');
  }

  @override
  Future<void> write({required String key, required String value}) async {}

  @override
  Future<void> delete({required String key}) async {
    deletedKeys.add(key);
  }
}
