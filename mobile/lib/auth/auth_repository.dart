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

  /// Creates an invited user's identity and sends email verification.
  /// This does not grant school access until the one-time invitation is redeemed.
  Future<void> startMemberInvitationRegistration({
    required String email,
    required String password,
  });

  /// Signs an existing identity-provider account in to finish an invitation after an
  /// app restart or when the user already has an account at another school.
  Future<void> startMemberInvitationSignIn({
    required String email,
    required String password,
  });

  /// Requires verified email and redeems the school-issued one-time invitation.
  Future<AccountContext> completeMemberInvitationRegistration({
    required String invitationCode,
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
  static const emailNotVerified = 'email_not_verified';
  static const networkUnavailable = 'network_unavailable';
  static const serviceUnavailable = 'service_unavailable';
  static const unexpected = 'unexpected';
}
