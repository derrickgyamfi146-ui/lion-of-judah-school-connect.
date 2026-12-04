// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/auth_session_controller.dart';
import 'package:lion_of_judah_school_connect/auth/member_invitation_accept_screen.dart';

void main() {
  testWidgets('creates account, waits for verification, then redeems invitation',
      (tester) async {
    final repository = _FakeAuthRepository();
    var accepted = false;
    await tester.pumpWidget(MaterialApp(
      home: MemberInvitationAcceptScreen(
        session: AuthSessionController(repository),
        onAccepted: () => accepted = true,
      ),
    ));

    await tester.enterText(find.byType(TextFormField).at(0), 'parent@example.test');
    await tester.enterText(find.byType(TextFormField).at(1), 'strong-pass-123');
    await tester.enterText(find.byType(TextFormField).at(2), 'strong-pass-123');
    await tester.ensureVisible(find.text('Create account and send verification email'));
    await tester.tap(find.text('Create account and send verification email'));
    await tester.pumpAndSettle();

    expect(repository.registeredEmail, 'parent@example.test');
    expect(find.textContaining('verification email'), findsOneWidget);
    expect(accepted, isFalse);

    final code = 'x'.padRight(43, 'x');
    await tester.ensureVisible(find.byType(TextFormField).at(3));
    await tester.enterText(find.byType(TextFormField).at(3), code);
    await tester.ensureVisible(find.text('I have verified — accept invitation'));
    await tester.tap(find.text('I have verified — accept invitation'));
    await tester.pumpAndSettle();

    expect(repository.acceptedCode, code);
    expect(accepted, isTrue);
  });

  testWidgets('keeps invitation screen open when email is not verified',
      (tester) async {
    final repository = _FakeAuthRepository()
      ..completeError = const AuthFailure(
        AuthFailureCode.emailNotVerified,
        'Verify your email before accepting the invitation.',
      );
    await tester.pumpWidget(MaterialApp(
      home: MemberInvitationAcceptScreen(
        session: AuthSessionController(repository),
        onAccepted: () {},
      ),
    ));

    await tester.enterText(find.byType(TextFormField).at(0), 'parent@example.test');
    await tester.enterText(find.byType(TextFormField).at(1), 'strong-pass-123');
    await tester.enterText(find.byType(TextFormField).at(2), 'strong-pass-123');
    await tester.ensureVisible(find.text('Create account and send verification email'));
    await tester.tap(find.text('Create account and send verification email'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextFormField).at(3));
    await tester.enterText(find.byType(TextFormField).at(3), 'x'.padRight(43, 'x'));
    await tester.ensureVisible(find.text('I have verified — accept invitation'));
    await tester.tap(find.text('I have verified — accept invitation'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('invitation-registration-error')), findsOneWidget);
    expect(find.text('Verify your email before accepting the invitation.'), findsOneWidget);
    expect(find.text('I have verified — accept invitation'), findsOneWidget);
  });
}

class _FakeAuthRepository implements AuthRepository {
  String? registeredEmail;
  String? signedInInvitationEmail;
  String? acceptedCode;
  AuthFailure? completeError;

  AccountContext get _account => AccountContext(
        user: const SignedInUser(
          id: 'guardian-user',
          displayName: 'Approved Parent',
          accountActive: true,
        ),
        memberships: const [
          SchoolMembership(
            id: 'guardian-membership',
            schoolId: 'lion-school',
            schoolName: 'Lion of Judah International School',
            role: SchoolRole.parentGuardian,
            status: MembershipStatus.active,
          ),
        ],
        activeMembershipId: 'guardian-membership',
      );

  @override
  Future<AccountContext> signIn({
    required String identifier,
    required String password,
    String? administratorActivationCode,
  }) async => _account;

  @override
  Future<void> startMemberInvitationRegistration({
    required String email,
    required String password,
  }) async {
    registeredEmail = email;
  }

  @override
  Future<void> startMemberInvitationSignIn({
    required String email,
    required String password,
  }) async {
    signedInInvitationEmail = email;
  }

  @override
  Future<AccountContext> completeMemberInvitationRegistration({
    required String invitationCode,
  }) async {
    acceptedCode = invitationCode;
    final error = completeError;
    if (error != null) throw error;
    return _account;
  }

  @override
  Future<AccountContext> refreshAccountContext() async => _account;

  @override
  Future<void> signOut() async {}
}
