// Flutter 3.50 still requires this SDK library; its replacement package is not
// available to this app's declared dependencies.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/main.dart';

Future<void> scrollToText(WidgetTester tester, String value) async {
  final finder = find.text(value);
  await tester.scrollUntilVisible(
    finder,
    250,
    scrollable: find.byType(Scrollable).first,
  );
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

    await scrollToText(tester, 'School office');
    await scrollToText(tester, 'Lion of Judah\\nSchool Connect');
    await scrollToText(tester, 'Student registration');
    await scrollToText(tester, 'Classes and subjects');
    await scrollToText(tester, 'Attendance');
    await scrollToText(tester, 'Results');
    await scrollToText(tester, 'School fees');
    await scrollToText(tester, 'Parent communication');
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

    await scrollToText(tester, 'Secure shared school database');
    await scrollToText(tester, 'Not connected');
    await scrollToText(tester, 'Real school records');
    await scrollToText(tester, 'Not loaded');
    await scrollToText(tester,
        'No student or parent records are stored here. Before real use, school management must approve the system and its data process, and a secure shared service must be configured.');
    expect(find.text('Sign in'), findsNothing);
  });
}
