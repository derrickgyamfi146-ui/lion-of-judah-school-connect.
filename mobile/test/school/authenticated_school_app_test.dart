import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/auth_session_controller.dart';
import 'package:lion_of_judah_school_connect/data/school_cache_repository.dart';
import 'package:lion_of_judah_school_connect/data/local_data_lifecycle_repository.dart';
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

  testWidgets('warns about queued work and clears caches before signing out',
      (tester) async {
    final events = <String>[];
    final repository = _FakeAuthRepository()
      ..restoreResult = _account()
      ..events = events;
    final lifecycle = _FakeLocalDataLifecycleRepository(
      outstanding: 3,
      events: events,
    );

    await tester.pumpWidget(AuthenticatedSchoolApp(
      session: AuthSessionController(repository),
      cache: SchoolCacheRepository(),
      localDataLifecycleRepository: lifecycle,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();

    expect(find.text('Unsent work is still on this device'), findsOneWidget);
    expect(events, ['count-pending']);

    await tester.tap(find.text('Sign out and keep work'));
    await tester.pumpAndSettle();

    expect(events, ['count-pending', 'clear-caches', 'auth-signout']);
    expect(lifecycle.cleared, isTrue);
    expect(find.text('Welcome. Choose the section you belong to, then sign in with the details provided by your school.'),
        findsOneWidget);
  });

  testWidgets('does not sign out when private cache cleanup fails',
      (tester) async {
    final events = <String>[];
    final repository = _FakeAuthRepository()
      ..restoreResult = _account()
      ..events = events;
    final lifecycle = _FakeLocalDataLifecycleRepository(
      outstanding: 0,
      events: events,
      failCleanup: true,
    );

    await tester.pumpWidget(AuthenticatedSchoolApp(
      session: AuthSessionController(repository),
      cache: SchoolCacheRepository(),
      localDataLifecycleRepository: lifecycle,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();

    expect(events, ['count-pending', 'clear-caches']);
    expect(repository.signOutCalls, 0);
    expect(find.text('Lion of Judah'), findsOneWidget);
    expect(
      find.textContaining('Downloaded school data could not be cleared.'),
      findsOneWidget,
    );
  });

  testWidgets('starts at sign in when no saved session can be restored',
      (tester) async {
    final repository = _FakeAuthRepository();
    await tester.pumpWidget(AuthenticatedSchoolApp(
      session: AuthSessionController(repository),
      cache: SchoolCacheRepository(),
    ));

    await tester.pumpAndSettle();

    expect(find.text('Welcome. Choose the section you belong to, then sign in with the details provided by your school.'),
        findsOneWidget);
    expect(repository.signInCalls, 0);
    expect(find.text('Lion of Judah School Connect'), findsOneWidget);
  });
}

class _FakeAuthRepository implements AuthRepository {
  int signInCalls = 0;
  int refreshCalls = 0;
  AccountContext? restoreResult;
  int signOutCalls = 0;
  List<String>? events;

  @override
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
    String? administratorActivationCode,
  }) async {
    signInCalls++;
    throw const AuthFailure(
      AuthFailureCode.invalidCredentials,
      'Test only. No real provider is configured.',
    );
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
  }) async => _account();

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
  Future<void> signOut() async {
    signOutCalls++;
    events?.add('auth-signout');
  }
}

class _FakeLocalDataLifecycleRepository extends LocalDataLifecycleRepository {
  _FakeLocalDataLifecycleRepository({
    required this.outstanding,
    required this.events,
    this.failCleanup = false,
  });

  final int outstanding;
  final List<String> events;
  final bool failCleanup;
  bool cleared = false;

  @override
  Future<int> outstandingWorkCount({required String userId}) async {
    events.add('count-pending');
    expect(userId, 'test-user');
    return outstanding;
  }

  @override
  Future<void> clearCachedData() async {
    events.add('clear-caches');
    if (failCleanup) throw StateError('Simulated cache cleanup failure');
    cleared = true;
  }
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
