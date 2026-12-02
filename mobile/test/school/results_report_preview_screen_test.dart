// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/school/results_report_preview_screen.dart';

void main() {
  testWidgets('shows a clearly labelled sample report card', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: ResultsReportPreviewScreen(),
    ));

    expect(find.text('Student results'), findsOneWidget);
    expect(find.textContaining('DEMO REPORT CARD'), findsOneWidget);
    expect(find.text('Sample Student'), findsOneWidget);
    expect(find.text('Overall average'), findsOneWidget);
    expect(find.text('Mathematics'), findsOneWidget);
  });

  testWidgets('changes marks when another term is selected', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: ResultsReportPreviewScreen(),
    ));

    final firstAverage = find.text('80.2%');
    expect(firstAverage, findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Third Term').last);
    await tester.pumpAndSettle();

    expect(find.text('87.7%'), findsOneWidget);
  });
}
