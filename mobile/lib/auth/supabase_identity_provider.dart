import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_repository.dart';
import 'secure_auth_repository.dart';
import 'school_api_client.dart';
import 'session_token_store.dart';

/// Supabase Auth adapter. School roles and memberships are still resolved
/// exclusively by the trusted school API after Supabase verifies identity.
class SupabaseIdentityProviderSessionClient
    implements IdentityProviderSessionClient {
  SupabaseIdentityProviderSessionClient({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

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
      final response = await _client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final session = response.session;
      if (session == null || response.user == null) {
        throw const AuthFailure(
          AuthFailureCode.invalidCredentials,
          'The sign-in service did not return a valid session.',
        );
      }
      if (response.user!.emailConfirmedAt == null) {
        throw const AuthFailure(
          AuthFailureCode.emailNotVerified,
          'Verify your email address, then sign in again.',
        );
      }
      return _tokensFor(session);
    } on AuthFailure {
      rethrow;
    } on AuthException catch (error) {
      throw _mapError(error);
    } catch (_) {
      throw const AuthFailure(
        AuthFailureCode.serviceUnavailable,
        'The sign-in service is unavailable. Check your internet connection and try again.',
      );
    }
  }

  @override
  Future<SessionTokens?> createAccount({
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
      final response = await _client.auth.signUp(
        email: normalizedEmail,
        password: password,
      );
      final session = response.session;
      // When email confirmation is enabled, Supabase deliberately returns no
      // session until the person clicks the email link. The invitation screen
      // will ask them to sign in after verification before redeeming the code.
      if (session == null || response.user?.emailConfirmedAt == null) {
        return null;
      }
      return _tokensFor(session);
    } on AuthFailure {
      rethrow;
    } on AuthException catch (error) {
      throw _mapError(error);
    } catch (_) {
      throw const AuthFailure(
        AuthFailureCode.serviceUnavailable,
        'The account could not be created. Check your details and try again.',
      );
    }
  }

  @override
  Future<SessionTokens> signInForInvitation({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim();
    try {
      final response = await _client.auth.signInWithPassword(
        email: normalizedEmail,
        password: password,
      );
      final user = response.user;
      final session = response.session;
      if (user == null || session == null) {
        throw const AuthFailure(
          AuthFailureCode.sessionExpired,
          'Sign in again to continue.',
        );
      }
      if (user.emailConfirmedAt == null) {
        await _client.auth.resend(
          type: OtpType.signup,
          email: normalizedEmail,
        );
        throw const AuthFailure(
          AuthFailureCode.emailNotVerified,
          'Your email is not verified yet. We sent another verification email. Open it, then return and continue.',
        );
      }
      return _tokensFor(session);
    } on AuthFailure {
      rethrow;
    } on AuthException catch (error) {
      if (error.message.toLowerCase().contains('email not confirmed')) {
        try {
          await _client.auth.resend(
            type: OtpType.signup,
            email: normalizedEmail,
          );
        } on AuthException {
          // Preserve the original unverified-email message.
        }
        throw const AuthFailure(
          AuthFailureCode.emailNotVerified,
          'Your email is not verified yet. We sent a verification email if this address can receive one. Open it, then return and continue.',
        );
      }
      throw _mapError(error);
    }
  }

  @override
  Future<SessionTokens> refreshVerifiedEmailSession() async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw const AuthFailure(
        AuthFailureCode.sessionExpired,
        'Sign in with your email and password again to finish the invitation.',
      );
    }
    try {
      final response = await _client.auth.getUser();
      final verifiedUser = response.user;
      if (verifiedUser == null || verifiedUser.emailConfirmedAt == null) {
        throw const AuthFailure(
          AuthFailureCode.emailNotVerified,
          'Open the Supabase verification email, confirm your address, then return and try again.',
        );
      }
      final session = _client.auth.currentSession;
      if (session == null) {
        throw const AuthFailure(
          AuthFailureCode.sessionExpired,
          'Sign in again to continue.',
        );
      }
      return _tokensFor(session);
    } on AuthFailure {
      rethrow;
    } on AuthException catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<SessionTokens> refresh(SessionTokens currentTokens) async {
    try {
      final response = await _client.auth.refreshSession(
        currentTokens.refreshToken,
      );
      final session = response.session;
      if (session == null) {
        throw const AuthFailure(
          AuthFailureCode.sessionExpired,
          'Your sign-in has expired. Sign in again.',
        );
      }
      return _tokensFor(session);
    } on AuthFailure {
      rethrow;
    } on AuthException catch (error) {
      throw _mapError(error);
    }
  }

  /// Used by school API requests. Supabase SDK maintains and refreshes its
  /// own persisted session; the school API validates the resulting JWT.
  Future<String> freshAccessToken() async {
    var session = _client.auth.currentSession;
    if (session == null || session.accessToken.trim().isEmpty) {
      throw const AuthFailure(
        AuthFailureCode.sessionExpired,
        'Sign in again to continue.',
      );
    }
    final expiresAt = session.expiresAt;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (expiresAt != null && expiresAt <= now + 45) {
      try {
        final refreshed = await _client.auth.refreshSession(session.refreshToken);
        session = refreshed.session;
      } on AuthException catch (error) {
        throw _mapError(error);
      }
    }
    if (session == null || session.accessToken.trim().isEmpty) {
      throw const AuthFailure(
        AuthFailureCode.sessionExpired,
        'Your sign-in has expired. Sign in again.',
      );
    }
    return session.accessToken;
  }

  @override
  Future<void> signOut(SessionTokens? currentTokens) =>
      _client.auth.signOut(scope: SignOutScope.global);

  SessionTokens _tokensFor(Session session) => SessionTokens(
        accessToken: session.accessToken,
        refreshToken: session.refreshToken,
      );

  AuthFailure _mapError(AuthException error) {
    final message = error.message.toLowerCase();
    if (message.contains('invalid login credentials') ||
        message.contains('invalid email or password') ||
        message.contains('user not found')) {
      return const AuthFailure(
        AuthFailureCode.invalidCredentials,
        'The email or password is incorrect. Check and try again.',
      );
    }
    if (message.contains('email not confirmed')) {
      return const AuthFailure(
        AuthFailureCode.emailNotVerified,
        'Verify your email address, then sign in again.',
      );
    }
    if (message.contains('already registered') ||
        message.contains('already been registered')) {
      return const AuthFailure(
        AuthFailureCode.invalidCredentials,
        'An account already exists for this email. Sign in instead.',
      );
    }
    if (message.contains('too many requests') ||
        message.contains('rate limit')) {
      return const AuthFailure(
        AuthFailureCode.serviceUnavailable,
        'Too many attempts. Wait a little and try again.',
      );
    }
    if (message.contains('network') || message.contains('socket')) {
      return const AuthFailure(
        AuthFailureCode.networkUnavailable,
        'Internet connection problem. Check your connection and try again.',
      );
    }
    return const AuthFailure(
      AuthFailureCode.serviceUnavailable,
      'The sign-in service is unavailable. Please try again later.',
    );
  }

  bool _looksLikeEmail(String value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+
}

/// Uses the Supabase SDK's refreshed access token for every trusted API call.
SchoolApiClient createSupabaseSchoolApiClient({required Uri baseUri, required SupabaseIdentityProviderSessionClient identityProvider}) {
  return SchoolApiClient(
    baseUri: baseUri,
    accessTokenProvider: identityProvider.freshAccessToken,
  );
}
).hasMatch(value);
}

/// Uses the Supabase SDK's refreshed access token for every trusted API call.
SchoolApiClient createSupabaseSchoolApiClient({required Uri baseUri, required SupabaseIdentityProviderSessionClient identityProvider}) {
  return SchoolApiClient(
    baseUri: baseUri,
    accessTokenProvider: identityProvider.freshAccessToken,
  );
}
