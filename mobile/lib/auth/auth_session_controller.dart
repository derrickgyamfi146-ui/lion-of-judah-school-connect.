import 'account_models.dart';
import 'auth_repository.dart';

enum AuthSessionStatus {
  signedOut,
  signingIn,
  authenticated,
  refreshing,
  reauthenticationRequired,
}

/// Coordinates the in-memory account session.
///
/// Credentials and access tokens remain inside the concrete authentication
/// adapter and Android secure storage. This controller is not a server-side
/// authorization layer and must never be treated as one.
class AuthSessionController {
  AuthSessionController(this._repository);

  final AuthRepository _repository;

  AuthSessionStatus _status = AuthSessionStatus.signedOut;
  AccountContext? _account;

  AuthSessionStatus get status => _status;
  AccountContext? get account => _account;
  SchoolMembership? get activeMembership => _account?.activeMembership;
  bool get isAuthenticated =>
      _status == AuthSessionStatus.authenticated &&
      _account?.canEnterSchoolApp == true;

  Future<AccountContext> signIn({
    required String identifier,
    required String password,
    String? administratorActivationCode,
  }) async {
    _status = AuthSessionStatus.signingIn;
    _account = null;
    try {
      final account = await _repository.signIn(
        identifier: identifier,
        password: password,
        administratorActivationCode: administratorActivationCode,
      );
      _requireUsableAccount(account);
      _account = account;
      _status = AuthSessionStatus.authenticated;
      return account;
    } catch (_) {
      _account = null;
      _status = AuthSessionStatus.signedOut;
      rethrow;
    }
  }

  Future<void> startMemberInvitationRegistration({
    required String email,
    required String password,
  }) {
    return _repository.startMemberInvitationRegistration(
      email: email,
      password: password,
    );
  }

  Future<void> startMemberInvitationSignIn({
    required String email,
    required String password,
  }) {
    return _repository.startMemberInvitationSignIn(
      email: email,
      password: password,
    );
  }

  Future<AccountContext> completeMemberInvitationRegistration({
    required String invitationCode,
  }) async {
    _status = AuthSessionStatus.signingIn;
    _account = null;
    try {
      final account = await _repository.completeMemberInvitationRegistration(
        invitationCode: invitationCode,
      );
      _requireUsableAccount(account);
      _account = account;
      _status = AuthSessionStatus.authenticated;
      return account;
    } catch (_) {
      _account = null;
      _status = AuthSessionStatus.signedOut;
      rethrow;
    }
  }

  /// Refreshes membership and account state from the authentication service.
  ///
  /// If refresh fails, the in-memory session is invalidated. The UI may still
  /// explain that locally cached data exists, but must not treat stale roles
  /// as current permission to perform protected actions.
  Future<AccountContext> refresh() async {
    if (_account == null) {
      throw const AuthFailure(
        AuthFailureCode.membershipUnavailable,
        'Sign in again to continue.',
      );
    }

    _status = AuthSessionStatus.refreshing;
    try {
      final refreshed = await _repository.refreshAccountContext();
      _requireUsableAccount(refreshed);
      _account = refreshed;
      _status = AuthSessionStatus.authenticated;
      return refreshed;
    } catch (_) {
      _account = null;
      _status = AuthSessionStatus.reauthenticationRequired;
      rethrow;
    }
  }

  /// Attempts to restore a previously saved server session at app startup.
  ///
  /// The repository must load tokens from secure storage and revalidate the
  /// account with the server. Cached account roles are never restored alone.
  Future<AccountContext?> restoreSession() async {
    if (_status == AuthSessionStatus.signingIn ||
        _status == AuthSessionStatus.refreshing) {
      throw StateError('An authentication operation is already in progress');
    }

    _status = AuthSessionStatus.refreshing;
    _account = null;
    try {
      final restored = await _repository.refreshAccountContext();
      _requireUsableAccount(restored);
      _account = restored;
      _status = AuthSessionStatus.authenticated;
      return restored;
    } on AuthFailure catch (error) {
      _account = null;
      _status = error.code == AuthFailureCode.membershipUnavailable
          ? AuthSessionStatus.signedOut
          : AuthSessionStatus.reauthenticationRequired;
      rethrow;
    } catch (_) {
      _account = null;
      _status = AuthSessionStatus.reauthenticationRequired;
      rethrow;
    }
  }

  /// Switches between active memberships already supplied by the server.
  /// No permissions are granted by this local selection.
  AccountContext selectSchool(String membershipId) {
    final current = _account;
    if (_status != AuthSessionStatus.authenticated || current == null) {
      throw StateError('There is no authenticated account session');
    }
    final selected = current.selectMembership(membershipId);
    _account = selected;
    return selected;
  }

  /// Clears app session state even if remote sign-out reports an error.
  Future<void> signOut() async {
    try {
      await _repository.signOut();
    } finally {
      _account = null;
      _status = AuthSessionStatus.signedOut;
    }
  }

  void _requireUsableAccount(AccountContext account) {
    if (account.user.id.trim().isEmpty || !account.canEnterSchoolApp) {
      throw const AuthFailure(
        AuthFailureCode.membershipUnavailable,
        'This account has no active school access. Contact the school administrator.',
      );
    }
  }
}
