import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Access and refresh tokens issued by the trusted authentication service.
///
/// Passwords must never be stored in this object. Do not put these values in
/// SQLite, logs, analytics, or crash reports.
class SessionTokens {
  const SessionTokens({
    required this.accessToken,
    this.refreshToken,
  });

  final String accessToken;
  final String? refreshToken;

  bool get isUsable => accessToken.trim().isNotEmpty;
}

/// Contract used by the authentication adapter to persist session secrets.
abstract interface class SessionTokenStore {
  Future<SessionTokens?> read();
  Future<void> write(SessionTokens tokens);
  Future<void> clear();
}

/// Small key/value boundary makes token-store behaviour testable without
/// invoking Android platform channels.
abstract interface class SecureKeyValueStorage {
  Future<String?> read({required String key});
  Future<void> write({required String key, required String value});
  Future<void> delete({required String key});
}

/// Production adapter backed by flutter_secure_storage.
///
/// On Android, the plugin encrypts values using RSA-OAEP key wrapping and
/// AES-GCM storage encryption by default. Keep the default cipher settings
/// unless a reviewed security decision requires otherwise.
class FlutterSecureKeyValueStorage implements SecureKeyValueStorage {
  FlutterSecureKeyValueStorage({
    FlutterSecureStorage? storage,
  }) : _storage = storage ??
            FlutterSecureStorage(
              // Do not let a Keystore unwrap error silently reset the whole
              // encrypted preference store. It may contain the SQLCipher or
              // AES-GCM key for offline drafts. Surface the error and keep
              // ciphertext intact so an explicit recovery process can run.
              aOptions: AndroidOptions(resetOnError: false),
            );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read({required String key}) => _storage.read(key: key);

  @override
  Future<void> write({required String key, required String value}) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete({required String key}) => _storage.delete(key: key);
}

/// Stores only server-issued tokens in the operating system's secure store.
///
/// The access token is written last as a commit marker. If an interrupted
/// write leaves no access token, the next read safely treats the device as
/// signed out rather than using an incomplete token pair.
class SecureSessionTokenStore implements SessionTokenStore {
  SecureSessionTokenStore(this._storage);

  static const _accessTokenKey = 'lion_school.session.access_token.v1';
  static const _refreshTokenKey = 'lion_school.session.refresh_token.v1';

  final SecureKeyValueStorage _storage;

  @override
  Future<SessionTokens?> read() async {
    final accessToken = await _storage.read(key: _accessTokenKey);
    if (accessToken == null || accessToken.trim().isEmpty) return null;
    final refreshToken = await _storage.read(key: _refreshTokenKey);
    return SessionTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
  }

  /// Suitable as the [SchoolApiClient.accessTokenProvider] callback:
  /// `accessTokenProvider: tokenStore.readAccessToken`.
  ///
  /// An empty value deliberately lets the API client reject the request as
  /// unauthenticated. This method never refreshes or invents a token.
  Future<String> readAccessToken() async =>
      (await read())?.accessToken ?? '';

  @override
  Future<void> write(SessionTokens tokens) async {
    if (!tokens.isUsable) {
      throw ArgumentError.value(
        tokens.accessToken,
        'accessToken',
        'A non-empty server-issued access token is required.',
      );
    }

    // Invalidate the old pair before replacing it. This avoids retaining an
    // old access token alongside a partially written new refresh token.
    await _storage.delete(key: _accessTokenKey);
    final refreshToken = tokens.refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) {
      await _storage.delete(key: _refreshTokenKey);
    } else {
      await _storage.write(key: _refreshTokenKey, value: refreshToken);
    }
    await _storage.write(key: _accessTokenKey, value: tokens.accessToken);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: _accessTokenKey);
    await _storage.delete(key: _refreshTokenKey);
  }
}
