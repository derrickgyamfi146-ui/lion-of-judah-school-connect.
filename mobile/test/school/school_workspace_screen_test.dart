// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/auth_session_controller.dart';
import 'package:lion_of_judah_school_connect/auth/school_api_client.dart';
import 'package:lion_of_judah_school_connect/data/school_cache_repository.dart';
import 'package:lion_of_judah_school_connect/school/school_workspace_screen.dart';

void main() {

  testWidgets('admin tools remain visible when no classes are cached',
      (tester) async {
    final session = AuthSessionController(_FakeAuthRepository());
    await session.signIn(identifier: 'admin@example.com', password: 'test');
    final cache = _EmptySchoolCacheRepository();

    await tester.pumpWidget(MaterialApp(
      home: SchoolWorkspaceScreen(session: session, cache: cache),
    ));
    await tester.pumpAndSettle();

    expect(find.text('School workspace'), findsOneWidget);
    expect(find.text('No classes loaded yet'), findsOneWidget);
    expect(find.text('School fees'), findsOneWidget);
    expect(find.text('School overview'), findsOneWidget);
    expect(find.text('Cached classes'), findsOneWidget);
    expect(find.text('Cached students'), findsOneWidget);
    expect(find.text('0'), findsNWidgets(2));
    expect(find.textContaining('You can still open the school tools'), findsNothing);
  });

  testWidgets('authorised school members can open the timetable and calendar', (tester) async {
    final session = AuthSessionController(_FakeAuthRepository());
    await session.signIn(identifier: 'admin@example.com', password: 'test');

    await tester.pumpWidget(MaterialApp(
      home: SchoolWorkspaceScreen(
        session: session,
        cache: _EmptySchoolCacheRepository(),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Timetable & calendar'), 300);
    expect(find.text('Timetable & calendar'), findsOneWidget);
    await tester.tap(find.text('Timetable & calendar'));
    await tester.pumpAndSettle();

    expect(find.text('No timetable lessons have been added yet.'), findsOneWidget);
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.text('No school events have been published.'), findsOneWidget);
  });

  testWidgets('school administrators receive the separate staff directory tool', (tester) async {
    final session = AuthSessionController(_FakeAuthRepository());
    await session.signIn(identifier: 'admin@example.com', password: 'test');
    final api = SchoolApiClient(
      baseUri: Uri.parse('https://api.school.example'),
      accessTokenProvider: () async => 'admin-token',
    );
    await tester.pumpWidget(MaterialApp(
      home: SchoolWorkspaceScreen(
        session: session,
        cache: _EmptySchoolCacheRepository(),
        guardianApi: api,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Staff directory'), 500);
    expect(find.text('Staff directory'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('School accounts'), 500);
    expect(find.text('School accounts'), findsOneWidget);
    api.close();
  });

  testWidgets('general staff do not receive the student workspace',
      (tester) async {
    final session = AuthSessionController(_FakeAuthRepository(
      role: SchoolRole.staff,
    ));
    await session.signIn(identifier: 'staff@example.com', password: 'test');
    final cache = _EmptySchoolCacheRepository();
    var signedOut = false;

    await tester.pumpWidget(MaterialApp(
      home: SchoolWorkspaceScreen(
        session: session,
        cache: cache,
        onSignOut: () async {
          signedOut = true;
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('dashboard-only access'), findsOneWidget);
    expect(find.text('School fees'), findsNothing);
    expect(find.text('No classes loaded yet'), findsNothing);
    expect(find.byTooltip('Sign out'), findsOneWidget);
    await tester.tap(find.byTooltip('Sign out'));
    await tester.pump();
    expect(signedOut, isTrue);
  });
}

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository({this.role = SchoolRole.schoolAdmin});

  final SchoolRole role;

  @override
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
    String? administratorActivationCode,
  }) async {
    return AccountContext(
      user: const SignedInUser(
        id: 'test-user',
        displayName: 'Test Office User',
        accountActive: true,
      ),
      memberships: [
        SchoolMembership(
          id: 'test-membership',
          schoolId: 'test-school',
          schoolName: 'Lion of Judah',
          role: role,
          status: MembershipStatus.active,
        ),
      ],
      activeMembershipId: 'test-membership',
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
  }) async => AccountContext(
        user: const SignedInUser(
          id: 'test-user',
          displayName: 'Test Office User',
          accountActive: true,
        ),
        memberships: [
          SchoolMembership(
            id: 'test-membership',
            schoolId: 'test-school',
            schoolName: 'Lion of Judah',
            role: role,
            status: MembershipStatus.active,
          ),
        ],
        activeMembershipId: 'test-membership',
      );

  @override
  Future<AccountContext> refreshAccountContext() async =>
      throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}

class _EmptySchoolCacheRepository extends SchoolCacheRepository {
  @override
  Future<List<SchoolClassRecord>> classesForSchool({
    required String schoolId,
    bool activeOnly = true,
  }) async => const <SchoolClassRecord>[];

  @override
  Future<List<CachedStudentRecord>> studentsForSchool({
    required String schoolId,
    String? classId,
    bool activeOnly = true,
  }) async => const <CachedStudentRecord>[];
}
