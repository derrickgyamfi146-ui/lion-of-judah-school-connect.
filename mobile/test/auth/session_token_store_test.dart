import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/session_token_store.dart';

void main() {
  test('reads and writes server-issued tokens', () async {
    final storage = _FakeSecureKeyValueStorage();
    final store = SecureSessionTokenStore(storage);

    await store.write(const SessionTokens(
      accessToken: 'access-from-server',
      refreshToken: 'refresh-from-server',
    ));

    final result = await store.read();
    expect(result?.accessToken, 'access-from-server');
    expect(result?.refreshToken, 'refresh-from-server');
  });

  test('exposes only the saved access token to API requests', () async {
    final store = SecureSessionTokenStore(_FakeSecureKeyValueStorage());
    expect(await store.readAccessToken(), isEmpty);

    await store.write(const SessionTokens(
      accessToken: 'access-from-server',
      refreshToken: 'refresh-from-server',
    ));

    expect(await store.readAccessToken(), 'access-from-server');
  });

  test('returns signed out when no access token exists', () async {
    final store = SecureSessionTokenStore(_FakeSecureKeyValueStorage());

    expect(await store.read(), isNull);
  });

  test('clears access and refresh tokens on sign out', () async {
    final storage = _FakeSecureKeyValueStorage();
    final store = SecureSessionTokenStore(storage);
    await store.write(const SessionTokens(
      accessToken: 'access',
      refreshToken: 'refresh',
    ));

    await store.clear();

    expect(await store.read(), isNull);
    expect(storage.values, isEmpty);
  });

  test('rejects an empty access token', () async {
    final storage = _FakeSecureKeyValueStorage();
    final store = SecureSessionTokenStore(storage);

    await expectLater(
      store.write(const SessionTokens(accessToken: '  ')),
      throwsArgumentError,
    );
    expect(storage.values, isEmpty);
  });

  test('does not expose a stale access token after interrupted replacement',
      () async {
    final storage = _FakeSecureKeyValueStorage()..failNextWrite = true;
    final store = SecureSessionTokenStore(storage);

    await expectLater(
      store.write(const SessionTokens(
        accessToken: 'new-access',
        refreshToken: 'new-refresh',
      )),
      throwsStateError,
    );

    expect(await store.read(), isNull);
  });
}

class _FakeSecureKeyValueStorage implements SecureKeyValueStorage {
  final Map<String, String> values = {};
  bool failNextWrite = false;

  @override
  Future<String?> read({required String key}) async => values[key];

  @override
  Future<void> write({required String key, required String value}) async {
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('Simulated secure storage failure');
    }
    values[key] = value;
  }

  @override
  Future<void> delete({required String key}) async {
    values.remove(key);
  }
}
