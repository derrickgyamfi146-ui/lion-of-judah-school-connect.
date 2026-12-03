import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/main.dart';

void main() {
  testWidgets('app does not show a fake school preview when service is absent',
      (tester) async {
    await tester.pumpWidget(const SchoolSetupApp(
      message: 'The secure school server has not been connected yet.',
      detail: 'The app is ready to connect, but it needs the school API HTTPS address.',
    ));

    expect(find.text('Lion of Judah School Connect'), findsOneWidget);
    expect(find.text('The secure school server has not been connected yet.'),
        findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
    expect(find.textContaining('Real student and parent records'), findsOneWidget);
  });

  testWidgets('setup page clearly lists connected app foundations',
      (tester) async {
    await tester.pumpWidget(const SchoolSetupApp(
      message: 'Secure services are not configured.',
      detail: 'The school API address is required.',
    ));

    expect(find.text('Secure school sign-in integration'), findsOneWidget);
    expect(find.text('Role-protected school workspace'), findsOneWidget);
    expect(find.text('Offline attendance storage'), findsOneWidget);
    expect(find.text('Student, results and fee API connections'), findsOneWidget);
  });
}
