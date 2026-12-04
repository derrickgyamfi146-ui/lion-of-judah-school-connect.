import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/auth_session_controller.dart';

void main() {
  group('AuthSessionController', () {
    late _FakeAuthRepository repository;
    late AuthSessionController controller;

    setUp(() {
      repository = _FakeAuthRepository();
      controller = AuthSessionController(repository);
    });

    test('accepts a signed-in account with an active school membership',
        () async {
      final account = await controller.signIn(
        identifier: 'staff@example.test',
        password: 'not-a-real-password',
      );

      expect(controller.status, AuthSessionStatus.authenticated);
      expect(controller.isAuthenticated, isTrue);
      expect(account.activeMembership?.schoolId, 'school-a');
    });

    test('rejects accounts without active school access', () async {
      repository.signInResult = _account(
        memberships: const [
          SchoolMembership(
            id: 'membership-suspended',
            schoolId: 'school-a',
            schoolName: 'Example School',
            role: SchoolRole.teacher,
            status: MembershipStatus.suspended,
          ),
        ],
        activeMembershipId: 'membership-suspended',
      );

      await expectLater(
        controller.signIn(
          identifier: 'staff@example.test',
          password: 'password',
        ),
        throwsA(isA<AuthFailure>()),
      );
      expect(controller.status, AuthSessionStatus.signedOut);
      expect(controller.account, isNull);
    });

    test('restores a saved session only after server account validation',
        () async {
      final restored = await controller.restoreSession();

      expect(restored?.user.id, 'user-1');
      expect(controller.status, AuthSessionStatus.authenticated);
      expect(controller.isAuthenticated, isTrue);
    });

    test('requires reauthentication when saved session cannot be refreshed',
        () async {
      repository.refreshError = const AuthFailure(
        AuthFailureCode.networkUnavailable,
        'Network unavailable',
      );

      await expectLater(
        controller.restoreSession(),
        throwsA(isA<AuthFailure>()),
      );

      expect(controller.status, AuthSessionStatus.reauthenticationRequired);
      expect(controller.account, isNull);
      expect(controller.isAuthenticated, isFalse);
    });

    test('switches only to an active membership in the account context',
        () async {
      await controller.signIn(
        identifier: 'staff@example.test',
        password: 'password',
      );

      final selected = controller.selectSchool('membership-b');
      expect(selected.activeMembership?.schoolId, 'school-b');

      expect(
        () => controller.selectSchool('unknown-membership'),
        throwsArgumentError,
      );
      expect(
        () => controller.selectSchool('membership-suspended'),
        throwsArgumentError,
      );
    });

    test('invalidates the session when account refresh fails', () async {
      await controller.signIn(
        identifier: 'staff@example.test',
        password: 'password',
      );
      repository.refreshError = const AuthFailure(
        AuthFailureCode.networkUnavailable,
        'Network unavailable',
      );

      await expectLater(controller.refresh(), throwsA(isA<AuthFailure>()));

      expect(controller.status, AuthSessionStatus.reauthenticationRequired);
      expect(controller.account, isNull);
      expect(controller.isAuthenticated, isFalse);
    });

    test('clears local session even if remote sign-out fails', () async {
      await controller.signIn(
        identifier: 'staff@example.test',
        password: 'password',
      );
      repository.signOutError = StateError('Remote sign-out failed');

      await expectLater(controller.signOut(), throwsStateError);

      expect(controller.status, AuthSessionStatus.signedOut);
      expect(controller.account, isNull);
    });
  });
}

AccountContext _account({
  List<SchoolMembership>? memberships,
  String? activeMembershipId,
}) {
  final accountMemberships = memberships ??
      const [
        SchoolMembership(
          id: 'membership-a',
          schoolId: 'school-a',
          schoolName: 'Lion of Judah',
          role: SchoolRole.schoolAdmin,
          status: MembershipStatus.active,
        ),
        SchoolMembership(
          id: 'membership-b',
          schoolId: 'school-b',
          schoolName: 'Another School',
          role: SchoolRole.teacher,
          status: MembershipStatus.active,
        ),
        SchoolMembership(
          id: 'membership-suspended',
          schoolId: 'school-c',
          schoolName: 'Suspended School',
          role: SchoolRole.teacher,
          status: MembershipStatus.suspended,
        ),
      ];
  return AccountContext(
    user: const SignedInUser(
      id: 'user-1',
      displayName: 'Test User',
      accountActive: true,
    ),
    memberships: accountMemberships,
    activeMembershipId: activeMembershipId ?? accountMemberships.first.id,
  );
}

class _FakeAuthRepository implements AuthRepository {
  AccountContext signInResult = _account();
  AuthFailure? refreshError;
  Object? signOutError;

  @override
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
    String? administratorActivationCode,
  }) async {
    return signInResult;
  }

  @override
  Future<void> startMemberInvitationRegistration({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> startMemberInvitationSignIn({
    required String email,
    required String password,
  }) async {}

  @override
  Future<AccountContext> completeMemberInvitationRegistration({
    required String invitationCode,
  }) async => signInResult;

  @override
  Future<AccountContext> refreshAccountContext() async {
    final error = refreshError;
    if (error != null) throw error;
    return signInResult;
  }

  @override
  Future<void> signOut() async {
    final error = signOutError;
    if (error != null) throw error;
  }
}
