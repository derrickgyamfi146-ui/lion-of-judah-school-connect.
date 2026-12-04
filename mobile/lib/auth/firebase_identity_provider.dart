import 'package:firebase_auth/firebase_auth.dart';

import 'auth_repository.dart';
import 'school_api_client.dart';
import 'secure_auth_repository.dart';
import 'session_token_store.dart';

/// Firebase email/password adapter for school-authorized accounts.
///
/// Invitees can create a Firebase identity, but the school API grants a role
/// only after the school-issued single-use invitation is redeemed.
class FirebaseIdentityProviderSessionClient
    implements IdentityProviderSessionClient {
  FirebaseIdentityProviderSessionClient({FirebaseAuth? auth})
      : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  @override
  Future<SessionTokens> signIn({
    required String identifier,
    required String password,
  }) async {
    final email = identifier.trim();
    if (!_looksLikeEmail(email)) {
      throw const AuthFailure(
        AuthFailureCode.invalidCredentials,
        'Enter the email address provided for your school account.',
      );
    }
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw const AuthFailure(
          AuthFailureCode.invalidCredentials,
          'We could not verify this account. Check your details and try again.',
        );
      }
      return await _tokensFor(user);
    } on FirebaseAuthException catch (error) {
      throw _mapFirebaseError(error);
    }
  }

  @override
  Future<SessionTokens> createAccount({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim();
    if (!_looksLikeEmail(normalizedEmail)) {
      throw const AuthFailure(
        AuthFailureCode.invalidCredentials,
        'Enter a valid email address.',
      );
    }
    if (password.length < 8) {
      throw const AuthFailure(
        AuthFailureCode.invalidCredentials,
        'Use a password with at least 8 characters.',
      );
    }
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw const AuthFailure(
          AuthFailureCode.unexpected,
          'The identity service did not create the account.',
        );
      }
      await user.sendEmailVerification();
      return await _tokensFor(user);
    } on FirebaseAuthException catch (error) {
      throw _mapFirebaseError(error);
    }
  }

  @override
  Future<SessionTokens> signInForInvitation({
    required String email,
    required String password,
  }) async {
    final tokens = await signIn(identifier: email, password: password);
    final user = _auth.currentUser;
    if (user != null && !user.emailVerified) {
      try {
        await user.sendEmailVerification();
      } on FirebaseAuthException catch (error) {
        throw _mapFirebaseError(error);
      }
    }
    return tokens;
  }

  @override
  Future<SessionTokens> refreshVerifiedEmailSession() async {
    var user = _auth.currentUser;
    if (user == null) {
      throw const AuthFailure(
        AuthFailureCode.sessionExpired,
        'Sign in again to continue.',
      );
    }
    try {
      await user.reload();
      user = _auth.currentUser;
      if (user == null) {
        throw const AuthFailure(
          AuthFailureCode.sessionExpired,
          'Your sign-in has expired. Sign in again.',
        );
      }
      if (!user.emailVerified) {
        throw const AuthFailure(
          AuthFailureCode.emailNotVerified,
          'Open the verification email from Firebase, tap its verification link, then return and tap “I have verified”.',
        );
      }
      return await _tokensFor(user, forceRefresh: true);
    } on FirebaseAuthException catch (error) {
      throw _mapFirebaseError(error);
    }
  }

  @override
  Future<SessionTokens> refresh(SessionTokens currentTokens) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthFailure(
        AuthFailureCode.sessionExpired,
        'Your sign-in has expired. Sign in again.',
      );
    }
    try {
      // Firebase securely manages its refresh session and refreshes ID tokens
      // when needed. The school API accepts the standard one-hour token life.
      return await _tokensFor(user);
    } on FirebaseAuthException catch (error) {
      throw _mapFirebaseError(error);
    }
  }

  /// Obtain the current Firebase ID token for a protected API request.
  /// Firebase caches the token and refreshes it as it approaches expiry;
  /// avoid forcing a network refresh for every API call on limited data.
  Future<String> freshIdToken() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthFailure(
        AuthFailureCode.sessionExpired,
        'Sign in again to continue.',
      );
    }
    try {
      final token = await user.getIdToken();
      if (token == null || token.trim().isEmpty) {
        throw const AuthFailure(
          AuthFailureCode.sessionExpired,
          'Your sign-in has expired. Sign in again.',
        );
      }
      return token;
    } on FirebaseAuthException catch (error) {
      throw _mapFirebaseError(error);
    }
  }

  @override
  Future<void> signOut(SessionTokens? currentTokens) => _auth.signOut();

  Future<SessionTokens> _tokensFor(
    User user, {
    bool forceRefresh = false,
  }) async {
    final token = await user.getIdToken(forceRefresh);
    if (token == null || token.trim().isEmpty) {
      throw const AuthFailure(
        AuthFailureCode.sessionExpired,
        'The identity service did not return a valid session. Try again.',
      );
    }
    // Firebase's native SDK securely retains its refresh session. We store
    // only the current ID token in the app's secure token store.
    return SessionTokens(accessToken: token);
  }

  AuthFailure _mapFirebaseError(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-email':
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return const AuthFailure(
          AuthFailureCode.invalidCredentials,
          'The email or password is incorrect. Check and try again.',
        );
      case 'user-disabled':
        return const AuthFailure(
          AuthFailureCode.accountDisabled,
          'This account is disabled. Contact the school administrator.',
        );
      case 'network-request-failed':
        return const AuthFailure(
          AuthFailureCode.networkUnavailable,
          'Internet connection problem. Check your connection and try again.',
        );
      case 'too-many-requests':
        return const AuthFailure(
          AuthFailureCode.serviceUnavailable,
          'Too many attempts. Wait a little and try again.',
        );
      default:
        return const AuthFailure(
          AuthFailureCode.serviceUnavailable,
          'The sign-in service is unavailable. Please try again later.',
        );
    }
  }

  bool _looksLikeEmail(String value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);
}

/// Builds the school API client with the current Firebase ID token.
/// Firebase refreshes its cached token as needed. The server remains
/// responsible for school membership and role authorization.
SchoolApiClient createFirebaseSchoolApiClient({
  required Uri baseUri,
  required FirebaseIdentityProviderSessionClient identityProvider,
}) {
  return SchoolApiClient(
    baseUri: baseUri,
    accessTokenProvider: identityProvider.freshIdToken,
  );
}
