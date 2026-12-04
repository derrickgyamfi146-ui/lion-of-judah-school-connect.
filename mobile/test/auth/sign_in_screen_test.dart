// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/auth_session_controller.dart';
import 'package:lion_of_judah_school_connect/auth/sign_in_screen.dart';

void main() {
  testWidgets('valid credentials call the auth service and continue',
      (tester) async {
    final repository = _FakeAuthRepository();
    var continued = false;
    await tester.pumpWidget(MaterialApp(
      home: SignInScreen(
        session: AuthSessionController(repository),
        onSignedIn: () => continued = true,
      ),
    ));

    expect(find.byKey(const Key('school-sign-in-brand')), findsOneWidget);
    expect(find.text('LION OF JUDAH'), findsOneWidget);
    expect(find.text('INTERNATIONAL SCHOOL'), findsOneWidget);

    await _chooseRole(tester, 'Teacher');
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'teacher@lionofjudah.edu.gh',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(repository.lastIdentifier, 'teacher@lionofjudah.edu.gh');
    expect(repository.lastPassword, 'secret');
    expect(continued, isTrue);
    expect(repository.lastPassword, isNotEmpty);
  });

  testWidgets('shows safe service error and does not continue', (tester) async {
    final repository = _FakeAuthRepository()
      ..signInError = const AuthFailure(
        AuthFailureCode.invalidCredentials,
        'The sign-in details are not correct.',
      );
    var continued = false;
    await tester.pumpWidget(MaterialApp(
      home: SignInScreen(
        session: AuthSessionController(repository),
        onSignedIn: () => continued = true,
      ),
    ));

    await _chooseRole(tester, 'Teacher');
    await tester.enterText(find.byType(TextFormField).at(0), 'teacher');
    await tester.enterText(find.byType(TextFormField).at(1), 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sign-in-error')), findsOneWidget);
    expect(find.text('The sign-in details are not correct.'), findsOneWidget);
    expect(continued, isFalse);
  });

  testWidgets('requires a role and both credentials before calling service',
      (tester) async {
    final repository = _FakeAuthRepository();
    await tester.pumpWidget(MaterialApp(
      home: SignInScreen(
        session: AuthSessionController(repository),
        onSignedIn: () {},
      ),
    ));

    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();

    expect(find.text('Choose your section.'), findsOneWidget);
    expect(find.text('Enter your school email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(repository.signInCalls, 0);
  });

  testWidgets('does not let a role choice grant a different server role',
      (tester) async {
    final repository = _FakeAuthRepository()..role = SchoolRole.parentGuardian;
    var continued = false;
    await tester.pumpWidget(MaterialApp(
      home: SignInScreen(
        session: AuthSessionController(repository),
        onSignedIn: () => continued = true,
      ),
    ));

    await _chooseRole(tester, 'Administrator');
    await tester.enterText(find.byType(TextFormField).at(1), 'parent@example.com');
    await tester.enterText(find.byType(TextFormField).at(2), 'secret');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(continued, isFalse);
    expect(repository.signOutCalls, 1);
    expect(find.textContaining('not registered as Administrator'), findsOneWidget);
  });

  testWidgets('administrator selection explains school approval requirement',
      (tester) async {
    final repository = _FakeAuthRepository();
    await tester.pumpWidget(MaterialApp(
      home: SignInScreen(
        session: AuthSessionController(repository),
        onSignedIn: () {},
      ),
    ));

    await _chooseRole(tester, 'Administrator');

    expect(find.byKey(const Key('administrator-access-notice')), findsOneWidget);
    expect(find.byKey(const Key('administrator-activation-code')), findsOneWidget);
    expect(find.textContaining('does not grant administrator permissions'),
        findsOneWidget);
  });

  testWidgets('administrator first sign-in passes its activation code to authentication', (tester) async {
    final repository = _FakeAuthRepository()..role = SchoolRole.schoolAdmin;
    var continued = false;
    await tester.pumpWidget(MaterialApp(
      home: SignInScreen(
        session: AuthSessionController(repository),
        onSignedIn: () => continued = true,
      ),
    ));

    await _chooseRole(tester, 'Administrator');
    final code = '12345678';
    await tester.enterText(
      find.byKey(const Key('administrator-activation-code')),
      code,
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'admin@example.com');
    await tester.enterText(find.byType(TextFormField).at(2), 'secret');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(repository.lastActivationCode, code);
    expect(continued, isTrue);
  });

  testWidgets('parent and guardian use the same approved membership role',
      (tester) async {
    final repository = _FakeAuthRepository()
      ..role = SchoolRole.parentGuardian;
    var continued = false;
    await tester.pumpWidget(MaterialApp(
      home: SignInScreen(
        session: AuthSessionController(repository),
        onSignedIn: () => continued = true,
      ),
    ));

    await _chooseRole(tester, 'Parent / Guardian');
    await tester.enterText(find.byType(TextFormField).at(0), 'parent@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(continued, isTrue);
  });
}

Future<void> _chooseRole(WidgetTester tester, String role) async {
  await tester.tap(find.byKey(const Key('sign-in-role')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(role).last);
  await tester.pumpAndSettle();
}

class _FakeAuthRepository implements AuthRepository {
  int signInCalls = 0;
  int signOutCalls = 0;
  String? lastIdentifier;
  String? lastPassword;
  String? lastActivationCode;
  AuthFailure? signInError;
  SchoolRole role = SchoolRole.teacher;

  @override
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
    String? administratorActivationCode,
  }) async {
    signInCalls++;
    lastIdentifier = identifier;
    lastPassword = password;
    lastActivationCode = administratorActivationCode;
    final error = signInError;
    if (error != null) throw error;
    return AccountContext(
      user: const SignedInUser(
        id: 'user-1',
        displayName: 'School user',
        accountActive: true,
      ),
      memberships: [
        SchoolMembership(
          id: 'membership-1',
          schoolId: 'school-1',
          schoolName: 'Lion of Judah',
          role: role,
          status: MembershipStatus.active,
        ),
      ],
      activeMembershipId: 'membership-1',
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
          id: 'user-1',
          displayName: 'School user',
          accountActive: true,
        ),
        memberships: [
          SchoolMembership(
            id: 'membership-1',
            schoolId: 'school-1',
            schoolName: 'Lion of Judah',
            role: role,
            status: MembershipStatus.active,
          ),
        ],
        activeMembershipId: 'membership-1',
      );

  @override
  Future<AccountContext> refreshAccountContext() async =>
      throw UnimplementedError();

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}
