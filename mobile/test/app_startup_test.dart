// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/main.dart';

void main() {
  testWidgets('home screen opens a module when tapped', (tester) async {
    await tester.pumpWidget(const LionSchoolApp());

    expect(find.text('School modules'), findsOneWidget);
    await tester.tap(find.text('Attendance'));
    await tester.pumpAndSettle();

    expect(find.text('Daily class register'), findsOneWidget);
    expect(find.text('Mark present, absent, late or excused'), findsOneWidget);
  });

  testWidgets('timetable and calendar are available from home', (tester) async {
    await tester.pumpWidget(const LionSchoolApp());
    final scrollable = find.byType(Scrollable).first;

    await tester.scrollUntilVisible(find.text('Timetable'), 300,
        scrollable: scrollable);
    await tester.tap(find.text('Timetable'));
    await tester.pumpAndSettle();
    expect(find.text('Classes and lesson periods'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('School calendar'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('School calendar'));
    await tester.pumpAndSettle();
    expect(find.text('Term dates and events'), findsOneWidget);
  });
}
