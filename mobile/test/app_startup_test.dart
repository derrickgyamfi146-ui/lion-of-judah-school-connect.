// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/main.dart';

void main() {
  testWidgets('home screen opens the empty attendance section', (tester) async {
    await tester.pumpWidget(const LionSchoolApp());

    expect(find.text('School modules'), findsOneWidget);
    await tester.tap(find.byKey(const Key('module-attendance')));
    await tester.pumpAndSettle();

    expect(find.text('Daily attendance'), findsOneWidget);
    expect(find.text('No pupil records yet'), findsOneWidget);
  });
}
