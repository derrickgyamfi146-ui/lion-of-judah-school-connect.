// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/school/attendance_register_preview_screen.dart';

void main() {
  testWidgets('shows fictional class register and attendance totals',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AttendanceRegisterPreviewScreen(),
    ));

    expect(find.text('Daily attendance'), findsOneWidget);
    expect(find.textContaining('DEMO REGISTER'), findsOneWidget);
    expect(find.text('Ama Mensah'), findsOneWidget);
    expect(find.text('Present: 8'), findsOneWidget);
    expect(find.text('Absent: 0'), findsOneWidget);
  });

  testWidgets('updates totals when a pupil status changes', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AttendanceRegisterPreviewScreen(),
    ));

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Absent').last);
    await tester.pumpAndSettle();

    expect(find.text('Present: 7'), findsOneWidget);
    expect(find.text('Absent: 1'), findsOneWidget);
  });

  testWidgets('filters the register by attendance status', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AttendanceRegisterPreviewScreen(),
    ));

    await tester.tap(find.text('Absent').first);
    await tester.pumpAndSettle();

    expect(find.text('Ama Mensah'), findsNothing);
  });
}
