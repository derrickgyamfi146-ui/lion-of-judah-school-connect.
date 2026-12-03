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

    await tester.enterText(find.byType(TextFormField).at(0), 'teacher@lionofjudah.edu.gh');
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

    await tester.enterText(find.byType(TextFormField).at(0), 'teacher');
    await tester.enterText(find.byType(TextFormField).at(1), 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sign-in-error')), findsOneWidget);
    expect(find.text('The sign-in details are not correct.'), findsOneWidget);
    expect(continued, isFalse);
  });

  testWidgets('requires both fields before calling the service', (tester) async {
    final repository = _FakeAuthRepository();
    await tester.pumpWidget(MaterialApp(
      home: SignInScreen(
        session: AuthSessionController(repository),
        onSignedIn: () {},
      ),
    ));

    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();

    expect(find.text('Enter your school email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(repository.signInCalls, 0);
  });
}

class _FakeAuthRepository implements AuthRepository {
  int signInCalls = 0;
  String? lastIdentifier;
  String? lastPassword;
  AuthFailure? signInError;

  @override
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
  }) async {
    signInCalls++;
    lastIdentifier = identifier;
    lastPassword = password;
    final error = signInError;
    if (error != null) throw error;
    return const AccountContext(
      user: SignedInUser(
        id: 'user-1',
        displayName: 'Teacher',
        accountActive: true,
      ),
      memberships: [
        SchoolMembership(
          id: 'membership-1',
          schoolId: 'school-1',
          schoolName: 'Lion of Judah',
          role: SchoolRole.teacher,
          status: MembershipStatus.active,
        ),
      ],
      activeMembershipId: 'membership-1',
    );
  }

  @override
  Future<AccountContext> refreshAccountContext() async =>
      throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}
