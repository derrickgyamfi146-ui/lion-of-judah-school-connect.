// Flutter 3.50 still requires this SDK library; its replacement package is not
// available to this app's declared dependencies.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/main.dart';

void main() {
  testWidgets('unconfigured app opens a tappable branded school workspace',
      (tester) async {
    // Match the uploaded Galaxy A52 recording: 1080x2400 physical pixels
    // at 3x density gives a 360x800 logical phone viewport.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SchoolSetupApp(
      message: 'The shared school service is not connected yet.',
      detail: 'The secure school service is required.',
    ));

    expect(find.text('School office'), findsOneWidget);
    expect(find.text('LION OF JUDAH INTERNATIONAL SCHOOL'), findsOneWidget);
    expect(find.text('APP PREVIEW'), findsOneWidget);
    expect(find.text('Secure school service not connected'), findsOneWidget);
    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('Modules'), findsOneWidget);
    expect(find.text('Setup'), findsOneWidget);

    await tester.tap(find.text('Modules'));
    await tester.pumpAndSettle();

    // A RenderFlex overflow is surfaced as a tester exception. This protects
    // the two-column module cards at the actual handset width.
    expect(tester.takeException(), isNull);
    expect(find.text('All school features'), findsOneWidget);
    for (final title in [
      'Student registration',
      'Classes and subjects',
      'Attendance',
      'Results',
      'School fees',
      'Parent communication',
      'Homework',
      'Staff and duties',
      'Timetable and events',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
  });

  testWidgets('module cards open a detailed empty-state workflow',
      (tester) async {
    // Match the uploaded Galaxy A52 recording: 1080x2400 physical pixels
    // at 3x density gives a 360x800 logical phone viewport.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SchoolSetupApp(
      message: 'The shared school service is not connected yet.',
      detail: 'The secure school service is required.',
    ));

    await tester.tap(find.text('Modules'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Student registration'));
    await tester.pumpAndSettle();

    expect(find.text('What this section does'), findsOneWidget);
    expect(find.text('Typical workflow'), findsOneWidget);

    // The third workflow step and empty state are below the fold on a phone.
    // Scroll to each so the test checks the real handset layout rather than
    // assuming a desktop viewport.
    await tester.scrollUntilVisible(
      find.text('Submit securely when staff access is active'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Submit securely when staff access is active'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('No student records loaded'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('No student records loaded'), findsOneWidget);
    expect(find.textContaining('No example pupil names'), findsOneWidget);
  });

  testWidgets('setup tab clearly separates completed and blocked items',
      (tester) async {
    // Match the uploaded Galaxy A52 recording: 1080x2400 physical pixels
    // at 3x density gives a 360x800 logical phone viewport.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SchoolSetupApp(
      message: 'The shared school service is not connected yet.',
      detail: 'The secure school service is required.',
    ));

    await tester.tap(find.text('Setup'));
    await tester.pumpAndSettle();

    expect(find.text('Setup and connection'), findsOneWidget);
    expect(find.text('School owner approval'), findsOneWidget);
    expect(find.text('Received'), findsOneWidget);
    expect(find.text('Shared school database'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Real school records'), findsOneWidget);
    expect(find.text('Not loaded'), findsOneWidget);
    // The final readiness item and disclaimer are below the fold on a
    // handset-sized screen, so bring them into view before asserting.
    await tester.scrollUntilVisible(
      find.text('Production data encryption and recovery'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Production data encryption and recovery'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Do not use it to enter real school records'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('Do not use it to enter real school records'), findsOneWidget);
  });
}
