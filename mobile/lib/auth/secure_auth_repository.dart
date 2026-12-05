import 'package:http/http.dart' as http;

import 'account_models.dart';
import 'auth_repository.dart';
import 'school_api_client.dart';
import 'session_token_store.dart';

/// Provider-specific code implements this small boundary.
///
/// Implementations must use the provider's official HTTPS/OIDC flow. They
/// must return tokens issued by that provider and must never store passwords.
abstract interface class IdentityProviderSessionClient {
  Future<SessionTokens> signIn({
    required String identifier,
    required String password,
  });

  Future<SessionTokens?> createAccount({
    required String email,
    required String password,
  });

  Future<SessionTokens> signInForInvitation({
    required String email,
    required String password,
  });

  /// Reloads the provider account and returns a fresh session only when the
  /// email address has been verified.
  Future<SessionTokens> refreshVerifiedEmailSession();

  /// Exchanges the current refresh token for a fresh token pair.
  /// Throw [AuthFailure] with [AuthFailureCode.sessionExpired] when the
  /// provider says the refresh session is no longer valid.
  Future<SessionTokens> refresh(SessionTokens currentTokens);

  Future<void> signOut(SessionTokens? currentTokens);
}

/// Connects an identity provider, Android secure token storage and the school
/// API without tying the app to one provider.
///
/// The school API remains the authority for account status and memberships.
/// A provider token alone never grants access to a school.
class SecureAuthRepository implements AuthRepository {
  SecureAuthRepository({
    required IdentityProviderSessionClient identityProvider,
    required SessionTokenStore tokenStore,
    required SchoolApiClient schoolApi,
  })  : _identityProvider = identityProvider,
        _tokenStore = tokenStore,
        _schoolApi = schoolApi;

  final IdentityProviderSessionClient _identityProvider;
  final SessionTokenStore _tokenStore;
  final SchoolApiClient _schoolApi;

  @override
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
    String? administratorActivationCode,
  }) async {
    try {
      final tokens = await _identityProvider.signIn(
        identifier: identifier,
        password: password,
      );
      _requireTokens(tokens);
      await _tokenStore.write(tokens);

      final activationCode = administratorActivationCode?.trim() ?? '';
      if (activationCode.isNotEmpty) {
        try {
          await _schoolApi.redeemInitialAdminActivationCode(activationCode);
        } on SchoolApiException catch (error) {
          if (error.statusCode == 400 || error.statusCode == 403) {
            throw const AuthFailure(
              AuthFailureCode.membershipUnavailable,
              'The administrator activation code is invalid, expired, or already used. Check it or contact the school owner.',
            );
          }
          if (error.statusCode == 429) {
            throw const AuthFailure(
              AuthFailureCode.serviceUnavailable,
              'Too many activation attempts. Wait before trying again.',
            );
          }
          throw _mapApiError(error);
        }
      }

      final account = await _schoolApi.fetchAccountContext();
      _requireUsableAccount(account);
      return account;
    } on Object {
      await _tokenStore.clear();
      rethrow;
    }
  }

  @override
  Future<void> startMemberInvitationRegistration({
    required String email,
    required String password,
  }) async {
    try {
      // A pending email-confirmation signup may not produce an access token.
      // Clear any previous account first so it cannot be restored accidentally.
      await _tokenStore.clear();
      final tokens = await _identityProvider.createAccount(
        email: email,
        password: password,
      );
      if (tokens != null) {
        _requireTokens(tokens);
        await _tokenStore.write(tokens);
      }
    } on AuthFailure {
      rethrow;
    } catch (_) {
      await _tokenStore.clear();
      throw const AuthFailure(
        AuthFailureCode.serviceUnavailable,
        'The account could not be created. Check the details and try again.',
      );
    }
  }

  @override
  Future<void> startMemberInvitationSignIn({
    required String email,
    required String password,
  }) async {
    try {
      final tokens = await _identityProvider.signInForInvitation(
        email: email,
        password: password,
      );
      _requireTokens(tokens);
      await _tokenStore.write(tokens);
    } on AuthFailure {
      await _tokenStore.clear();
      rethrow;
    } catch (_) {
      await _tokenStore.clear();
      throw const AuthFailure(
        AuthFailureCode.serviceUnavailable,
        'The account could not be signed in. Check the details and try again.',
      );
    }
  }

  @override
  Future<AccountContext> completeMemberInvitationRegistration({
    required String invitationCode,
  }) async {
    try {
      final tokens = await _identityProvider.refreshVerifiedEmailSession();
      _requireTokens(tokens);
      await _tokenStore.write(tokens);
      try {
        await _schoolApi.redeemSchoolMemberInvitation(invitationCode);
      } on SchoolApiException catch (error) {
        if (error.statusCode == 400 || error.statusCode == 403) {
          throw const AuthFailure(
            AuthFailureCode.membershipUnavailable,
            'The school invitation is invalid, expired, revoked or already used. Ask the school for a new invitation.',
          );
        }
        if (error.statusCode == 429) {
          throw const AuthFailure(
            AuthFailureCode.serviceUnavailable,
            'Too many invitation attempts. Wait before trying again.',
          );
        }
        throw _mapApiError(error);
      }
      final account = await _schoolApi.fetchAccountContext();
      _requireUsableAccount(account);
      return account;
    } on AuthFailure catch (error) {
      // Keep the Supabase session and invitation code on screen when the only missing
      // step is clicking the email verification link.
      if (error.code != AuthFailureCode.emailNotVerified) {
        await _tokenStore.clear();
      }
      rethrow;
    } catch (_) {
      await _tokenStore.clear();
      rethrow;
    }
  }

  @override
  Future<AccountContext> refreshAccountContext() async {
    final current = await _tokenStore.read();
    if (current == null) {
      throw const AuthFailure(
        AuthFailureCode.sessionExpired,
        'Sign in again to continue.',
      );
    }

    try {
      final refreshed = await _identityProvider.refresh(current);
      _requireTokens(refreshed);
      await _tokenStore.write(refreshed);
      final account = await _schoolApi.fetchAccountContext();
      _requireUsableAccount(account);
      return account;
    } on AuthFailure catch (error) {
      if (error.code == AuthFailureCode.sessionExpired ||
          error.code == AuthFailureCode.accountDisabled ||
          error.code == AuthFailureCode.membershipUnavailable) {
        await _tokenStore.clear();
      }
      rethrow;
    } on SchoolApiException catch (error) {
      if (error.statusCode == 401) await _tokenStore.clear();
      throw _mapApiError(error);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      // Read inside the try so local secrets are still cleared if secure
      // storage itself fails while reading the current session.
      final current = await _tokenStore.read();
      await _identityProvider.signOut(current);
    } finally {
      await _tokenStore.clear();
    }
  }

  void _requireUsableAccount(AccountContext account) {
    if (!account.canEnterSchoolApp || account.user.id.trim().isEmpty) {
      throw const AuthFailure(
        AuthFailureCode.membershipUnavailable,
        'This account has no active school access. Contact the school administrator.',
      );
    }
  }

  void _requireTokens(SessionTokens tokens) {
    if (!tokens.isUsable) {
      throw const AuthFailure(
        AuthFailureCode.unexpected,
        'The identity provider returned an invalid session.',
      );
    }
  }

  AuthFailure _mapApiError(SchoolApiException error) {
    if (error.statusCode == 401) {
      return const AuthFailure(
        AuthFailureCode.sessionExpired,
        'Your session has expired. Sign in again.',
      );
    }
    return const AuthFailure(
      AuthFailureCode.serviceUnavailable,
      'The school account could not be verified. Please try again.',
    );
  }
}

/// Creates a school API client that always reads its bearer token from the
/// supplied secure store. No token is copied into SQLite or app preferences.
SchoolApiClient createSecureSchoolApiClient({
  required Uri baseUri,
  required SessionTokenStore tokenStore,
  http.Client? client,
}) {
  return SchoolApiClient(
    baseUri: baseUri,
    accessTokenProvider: () async =>
        (await tokenStore.read())?.accessToken ?? '',
    client: client,
  );
}
