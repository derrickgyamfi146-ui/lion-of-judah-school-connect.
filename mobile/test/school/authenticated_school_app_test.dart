// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/auth/account_models.dart';
import 'package:lion_of_judah_school_connect/auth/auth_repository.dart';
import 'package:lion_of_judah_school_connect/auth/auth_session_controller.dart';
import 'package:lion_of_judah_school_connect/data/school_cache_repository.dart';
import 'package:lion_of_judah_school_connect/school/authenticated_school_app.dart';

void main() {
  testWidgets('starts at sign in and does not invent a demo account',
      (tester) async {
    final repository = _FakeAuthRepository();
    await tester.pumpWidget(AuthenticatedSchoolApp(
      session: AuthSessionController(repository),
      cache: SchoolCacheRepository(),
    ));

    expect(find.text('Use the account details provided by your school.'),
        findsOneWidget);
    expect(repository.signInCalls, 0);
    expect(find.text('Lion of Judah School Connect'), findsOneWidget);
  });
}

class _FakeAuthRepository implements AuthRepository {
  int signInCalls = 0;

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
  Future<AccountContext> refreshAccountContext() async =>
      throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}