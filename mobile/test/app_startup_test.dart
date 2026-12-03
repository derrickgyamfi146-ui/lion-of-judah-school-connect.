// Flutter 3.50 still requires this SDK library; its replacement package is not
// available to this app's declared dependencies.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/main.dart';

Future<void> expectTextAfterScrolling(
  WidgetTester tester,
  Finder finder,
) async {
  final list = find.byType(ListView);
  for (var attempt = 0; attempt < 12 && finder.evaluate().isEmpty; attempt++) {
    await tester.drag(list, const Offset(0, -500));
    await tester.pumpAndSettle();
  }
  expect(finder, findsOneWidget);
}

void main() {
  testWidgets('setup opens the paper-first school office workspace',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SchoolSetupApp(
      message: 'The shared school service is not connected yet.',
      detail: 'Office-first setup information.',
    ));

    expect(find.text('School office'), findsOneWidget);
    await expectTextAfterScrolling(
      tester,
      find.text('Lion of Judah\nSchool Connect'),
    );
    for (final title in [
      'Student registration',
      'Classes and subjects',
      'Attendance',
      'Results',
      'School fees',
      'Parent communication',
    ]) {
      await expectTextAfterScrolling(tester, find.text(title));
    }
  });


  testWidgets('office module cards open their real readiness details',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SchoolSetupApp(
      message: 'The shared school service is not connected yet.',
      detail: 'Office-first setup information.',
    ));

    await expectTextAfterScrolling(tester, find.text('Student registration'));
    await tester.tap(find.text('Student registration'));
    await tester.pumpAndSettle();

    expect(find.text('CURRENT STATUS'), findsOneWidget);
    expect(
      find.textContaining('Encrypted offline drafts are implemented'),
      findsOneWidget,
    );
    expect(find.text('WHAT MUST HAPPEN NEXT'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('CURRENT STATUS'), findsNothing);
  });

  testWidgets('setup clearly says that records are not live yet',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SchoolSetupApp(
      message: 'Secure services are not configured.',
      detail: 'The school service is required.',
    ));

    await expectTextAfterScrolling(
      tester,
      find.text('Secure shared school database'),
    );
    await expectTextAfterScrolling(tester, find.text('Not connected'));
    await expectTextAfterScrolling(tester, find.text('Real school records'));
    await expectTextAfterScrolling(tester, find.text('Not loaded'));
    await expectTextAfterScrolling(
      tester,
      find.textContaining('No student or parent records are stored here.'),
    );
    expect(find.text('Sign in'), findsNothing);
  });
}
