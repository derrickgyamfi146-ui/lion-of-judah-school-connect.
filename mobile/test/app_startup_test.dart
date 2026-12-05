import 'dart:ui' show Size;

import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/main.dart';

void main() {
  Future<void> openWelcome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SchoolSetupApp(
      message: 'The shared school service is not connected yet.',
      detail: 'The secure school service is required.',
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('unconfigured app opens branded role selection', (tester) async {
    await openWelcome(tester);

    expect(find.text('LION OF JUDAH'), findsOneWidget);
    expect(find.text('INTERNATIONAL SCHOOL'), findsOneWidget);
    expect(find.text('Who are you?'), findsOneWidget);
    expect(find.text('Student'), findsOneWidget);
    expect(find.text('Parent'), findsOneWidget);
    expect(find.text('Teacher'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('role selection does not bypass unavailable secure sign-in',
      (tester) async {
    await openWelcome(tester);

    await tester.tap(find.byKey(const Key('role-choice-parentGuardian')));
    await tester.pumpAndSettle();

    expect(find.text('The shared school service is not connected yet.'),
        findsOneWidget);
    expect(find.text('The secure school service is required.'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
  });

  testWidgets('each role choice is visible and tappable without demo records',
      (tester) async {
    await openWelcome(tester);

    for (final role in [
      'student',
      'parentGuardian',
      'teacher',
      'schoolAdmin',
    ]) {
      expect(find.byKey(Key('role-choice-$role')), findsOneWidget);
    }
    expect(find.text('APP PREVIEW'), findsNothing);
    expect(find.text('No student records loaded'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
