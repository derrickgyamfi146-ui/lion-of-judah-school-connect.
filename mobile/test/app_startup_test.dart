// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/main.dart';

void main() {
  testWidgets('home screen opens a module when tapped', (tester) async {
    await tester.pumpWidget(const LionSchoolApp());

    expect(find.text('School modules'), findsOneWidget);
    await tester.tap(find.byKey(const Key('module-attendance')));
    await tester.pumpAndSettle();

    expect(find.text('Daily class register'), findsOneWidget);
    expect(find.text('Mark present, absent, late or excused'), findsOneWidget);
  });

  testWidgets('timetable and calendar are available from home', (tester) async {
    await tester.pumpWidget(const LionSchoolApp());
    final homeList = find.byType(ListView).first;

    final timetable = find.byKey(const Key('module-timetable'));
    await tester.dragUntilVisible(
      timetable,
      homeList,
      const Offset(0, -250),
    );
    await tester.tap(timetable);
    await tester.pumpAndSettle();
    expect(find.text('Timetable & calendar'), findsOneWidget);
    expect(find.text('Add lesson (device preview)'), findsOneWidget);
    expect(find.text('Mathematics'), findsOneWidget);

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
    expect(find.text('Timetable & calendar'), findsOneWidget);
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.text('School dates and events'), findsOneWidget);
    expect(find.text('Term begins'), findsOneWidget);
    expect(find.text('Add event (device preview)'), findsOneWidget);
  });
}
