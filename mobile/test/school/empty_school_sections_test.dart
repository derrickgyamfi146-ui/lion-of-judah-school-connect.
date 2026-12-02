// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/school/communication_preview_screen.dart';
import 'package:lion_of_judah_school_connect/school/homework_preview_screen.dart';
import 'package:lion_of_judah_school_connect/school/results_report_preview_screen.dart';
import 'package:lion_of_judah_school_connect/school/timetable_calendar_preview_screen.dart';

void main() {
  testWidgets('timetable and calendar show empty approved-data placeholders',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: TimetableCalendarPreviewScreen(),
    ));

    expect(find.text('Timetable'), findsOneWidget);
    expect(find.text('Calendar'), findsOneWidget);
    expect(find.text('No timetable added'), findsOneWidget);
    expect(find.text('No school events added'), findsNothing);

    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.text('No school events added'), findsOneWidget);
    expect(find.text('Term begins'), findsNothing);
    expect(find.text('JHS 1'), findsNothing);
  });

  testWidgets('homework contains no built-in assignment examples',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomeworkPreviewScreen()));

    expect(find.text('No homework available'), findsOneWidget);
    expect(find.text('Write a short composition'), findsNothing);
    expect(find.text('Practise fractions'), findsNothing);
    expect(find.text('Sample'), findsNothing);
  });

  testWidgets('communication contains no invented notices or drafts',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: CommunicationPreviewScreen()),
    );

    expect(find.text('No school messages yet'), findsOneWidget);
    expect(find.text('Parent meeting'), findsNothing);
    expect(find.text('Awofo nhyiam'), findsNothing);
    expect(find.textContaining('DEMO'), findsNothing);
  });

  testWidgets('results contains no sample pupil, marks or grades',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ResultsReportPreviewScreen()),
    );

    expect(find.text('No results available'), findsOneWidget);
    expect(find.text('Sample Student'), findsNothing);
    expect(find.text('84/100'), findsNothing);
    expect(find.text('DEMO-001'), findsNothing);
  });
}
