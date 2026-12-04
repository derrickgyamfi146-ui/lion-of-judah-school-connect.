import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/auth_session_controller.dart';
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/data/school_cache_repository.dart';
import 'package:lion_of_judah_school_connect/data/authenticated_roster_refresher.dart';

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository(this.context);

  final AccountContext context;

  @override
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
    String? administratorActivationCode,
  }) async => context;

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
  }) async => context;

  @override
  Future<AccountContext> refreshAccountContext() async => context;

  @override
  Future<void> signOut() async {}
}

const membership = SchoolMembership(
  id: 'membership-1',
  schoolId: 'school-1',
  schoolName: 'Lion of Judah',
  role: SchoolRole.teacher,
  status: MembershipStatus.active,
);

const account = AccountContext(
  user: SignedInUser(
    id: 'user-1',
    displayName: 'Teacher',
    accountActive: true,
  ),
  memberships: [membership],
  activeMembershipId: 'membership-1',
);

void main() {
  test('refuses roster refresh while signed out', () async {
    final session = AuthSessionController(FakeAuthRepository(account));
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.example.invalid'),
      accessTokenProvider: () async => 'test-token',
    );
    final refresher = AuthenticatedRosterRefresher(
      session: session,
      api: api,
      cache: SchoolCacheRepository(),
    );

    expect(
      () => refresher.refreshCurrentSchool(),
      throwsA(isA<StateError>()),
    );
    api.close();
  });

  test('uses the active membership school after sign in', () async {
    final session = AuthSessionController(FakeAuthRepository(account));
    await session.signIn(identifier: 'teacher', password: 'password');

    expect(session.isAuthenticated, isTrue);
    expect(session.activeMembership?.schoolId, 'school-1');
  });
}
