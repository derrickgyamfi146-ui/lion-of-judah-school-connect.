// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/main.dart';

void main() {
  testWidgets('development status compares repository and app honestly',
      (tester) async {
    await tester.pumpWidget(const LionSchoolApp());
    final status = find.byKey(const Key('development-status'));
    await tester.ensureVisible(status);
    await tester.tap(status);
    await tester.pumpAndSettle();

    expect(find.text('Development status'), findsOneWidget);
    expect(find.text('IN GITHUB'), findsWidgets);
    expect(find.text('IN THIS APP'), findsWidgets);

    // The status page is a long, lazily-built list. Scroll each assertion
    // into view so the test checks the rendered content, not off-screen text.
    await tester.ensureVisible(find.text('School fees'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No invoice entry'), findsOneWidget);

    final noFictionalData = find.textContaining('No fictional pupils');
    await tester.ensureVisible(noFictionalData);
    await tester.pumpAndSettle();
    expect(noFictionalData, findsOneWidget);
  });

  testWidgets('timetable and calendar are available without sample data',
      (tester) async {
    await tester.pumpWidget(const LionSchoolApp());
    final homeList = find.byType(ListView).first;

    final timetable = find.byKey(const Key('module-timetable'));
    await tester.dragUntilVisible(timetable, homeList, const Offset(0, -250));
    await tester.tap(timetable);
    await tester.pumpAndSettle();

    expect(find.text('Timetable & calendar'), findsOneWidget);
    expect(find.text('No timetable added'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    final calendar = find.byKey(const Key('module-school-calendar'));
    await tester.dragUntilVisible(
      calendar,
      find.byType(ListView).first,
      const Offset(0, -250),
    );
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();

    expect(find.text('No school events added'), findsOneWidget);
  });
}
