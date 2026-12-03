// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/auth_session_controller.dart';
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
    expect(find.textContaining('You can still open the school tools'), findsNothing);
  });

  testWidgets('general staff do not receive the student workspace',
      (tester) async {
    final session = AuthSessionController(_FakeAuthRepository(
      role: SchoolRole.staff,
    ));
    await session.signIn(identifier: 'staff@example.com', password: 'test');
    final cache = SchoolCacheRepository(
      localDatabase: LocalDatabase.forTesting(database),
    );

    await tester.pumpWidget(MaterialApp(
      home: SchoolWorkspaceScreen(session: session, cache: cache),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('dashboard-only access'), findsOneWidget);
    expect(find.text('School fees'), findsNothing);
    expect(find.text('No classes loaded yet'), findsNothing);
  });
}

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository({this.role = SchoolRole.schoolAdmin});

  final SchoolRole role;

  @override
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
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
}
