import 'account_models.dart';

/// Contract for the authentication provider adapter.
///
/// A concrete implementation must call a real authentication service over
/// HTTPS, validate server-issued identity/membership data, and use Android
/// secure storage for session secrets. Do not implement this with a local
/// hard-coded username/password or a role saved in SQLite.
abstract interface class AuthRepository {
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
    String? administratorActivationCode,
  });

  Future<AccountContext> refreshAccountContext();

  Future<void> signOut();
}

class AuthFailure implements Exception {
  const AuthFailure(this.code, this.message);

  /// Stable, non-secret code suitable for app logic and support diagnostics.
  final String code;

  /// Safe message that can be shown to the user.
  final String message;

  @override
  String toString() => 'AuthFailure($code): $message';
}

class AuthFailureCode {
  AuthFailureCode._();

  static const invalidCredentials = 'invalid_credentials';
  static const sessionExpired = 'session_expired';
  static const accountDisabled = 'account_disabled';
  static const membershipUnavailable = 'membership_unavailable';
  static const networkUnavailable = 'network_unavailable';
  static const serviceUnavailable = 'service_unavailable';
  static const unexpected = 'unexpected';
}
