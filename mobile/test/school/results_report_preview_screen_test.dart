// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/school/results_report_preview_screen.dart';

void main() {
  testWidgets('results remain empty until real reports are published',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: ResultsReportPreviewScreen(),
    ));

    expect(find.text('Student results'), findsOneWidget);
    expect(find.text('No results available'), findsOneWidget);
    expect(find.textContaining('authorised teacher'), findsOneWidget);
    expect(find.text('Sample Student'), findsNothing);
    expect(find.text('Mathematics'), findsNothing);
  });
}
