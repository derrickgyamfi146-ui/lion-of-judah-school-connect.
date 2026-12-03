import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/auth_session_controller.dart';
import 'package:lion_of_judah_school_connect/data/school_cache_repository.dart';
import 'package:lion_of_judah_school_connect/school/authenticated_school_app.dart';

void main() {
  testWidgets('restores a valid saved session into the school workspace',
      (tester) async {
    final repository = _FakeAuthRepository()..restoreResult = _account();
    await tester.pumpWidget(AuthenticatedSchoolApp(
      session: AuthSessionController(repository),
      cache: SchoolCacheRepository(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Lion of Judah'), findsOneWidget);
    expect(repository.refreshCalls, 1);
  });

  testWidgets('starts at sign in when no saved session can be restored',
      (tester) async {
    final repository = _FakeAuthRepository();
    await tester.pumpWidget(AuthenticatedSchoolApp(
      session: AuthSessionController(repository),
      cache: SchoolCacheRepository(),
    ));

    await tester.pumpAndSettle();

    expect(find.text('Sign in with the email address provided by your school.'),
        findsOneWidget);
    expect(repository.signInCalls, 0);
    expect(find.text('Lion of Judah School Connect'), findsOneWidget);
  });
}

class _FakeAuthRepository implements AuthRepository {
  int signInCalls = 0;
  int refreshCalls = 0;
  AccountContext? restoreResult;

  @override
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
  }) async {
    signInCalls++;
    throw const AuthFailure(
      AuthFailureCode.invalidCredentials,
      'Test only. No real provider is configured.',
    );
  }

  @override
  Future<AccountContext> refreshAccountContext() async {
    refreshCalls++;
    final result = restoreResult;
    if (result == null) {
      throw const AuthFailure(
        AuthFailureCode.networkUnavailable,
        'No saved session is available in this test.',
      );
    }
    return result;
  }

  @override
  Future<void> signOut() async {}
}
AccountContext _account() => const AccountContext(
      user: SignedInUser(
        id: 'test-user',
        displayName: 'Test User',
        accountActive: true,
      ),
      memberships: [
        SchoolMembership(
          id: 'test-membership',
          schoolId: 'test-school',
          schoolName: 'Lion of Judah',
          role: SchoolRole.schoolAdmin,
          status: MembershipStatus.active,
        ),
      ],
      activeMembershipId: 'test-membership',
    );
