// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/school/attendance_register_preview_screen.dart';

void main() {
  testWidgets('shows an empty attendance register without sample people',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AttendanceRegisterPreviewScreen(),
    ));

    expect(find.text('Daily attendance'), findsOneWidget);
    expect(find.text('No pupil records yet'), findsOneWidget);
    expect(find.textContaining('No sample pupil names'), findsOneWidget);
    expect(find.text('Ama Mensah'), findsNothing);
    expect(find.text('Kojo Boateng'), findsNothing);
  });
}
