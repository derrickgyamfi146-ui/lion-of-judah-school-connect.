import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/voice/school_record_speech.dart';

void main() {
  group('guardianInvoiceSpeechText', () {
    String money(Object? value) {
      final amount = int.tryParse(value?.toString() ?? '') ?? 0;
      return 'GH₵ ${(amount / 100).toStringAsFixed(2)}';
    }

    test('reads invoice number, description and GHS amounts', () {
      final text = guardianInvoiceSpeechText({
        'invoiceNumber': 'INV-2026-001',
        'description': 'Term one fees',
        'amountDuePesewas': 125000,
        'amountPaidPesewas': 50000,
        'balancePesewas': 75000,
        'dueDate': '2026-12-20',
      }, formatMoney: money);

      expect(text, contains('INV-2026-001'));
      expect(text, contains('Term one fees'));
      expect(text, contains('GH₵ 1250.00'));
      expect(text, contains('GH₵ 500.00'));
      expect(text, contains('GH₵ 750.00'));
      expect(text, contains('2026-12-20'));
    });

    test('does not invent an invoice number or due date when absent', () {
      final text = guardianInvoiceSpeechText(
        const <String, Object?>{
          'amountDuePesewas': 10000,
          'amountPaidPesewas': 0,
          'balancePesewas': 10000,
        },
        formatMoney: money,
      );

      expect(text, contains('Fee invoice'));
      expect(text, isNot(contains('Due date:')));
    });
  });

  group('guardianResultSpeechText', () {
    test('reads published mark and teacher comment', () {
      final text = guardianResultSpeechText({
        'subjectName': 'English Language',
        'assessmentName': 'Class test',
        'termName': 'Term 1',
        'score': '42',
        'maximumScore': '50',
        'teacherComment': 'Good progress',
      });

      expect(text, contains('English Language'));
      expect(text, contains('Class test'));
      expect(text, contains('42.00 out of 50.00'));
      expect(text, contains('84.0 percent'));
      expect(text, contains('Good progress'));
    });

    test('does not announce an invalid score as a real mark', () {
      final text = guardianResultSpeechText({
        'subjectName': 'Mathematics',
        'score': '70',
        'maximumScore': '60',
      });

      expect(text, contains('Score details are unavailable'));
      expect(text, isNot(contains('70.00 out of 60.00')));
    });
  });

  group('guardianAttendanceSpeechText', () {
    test('reads only the displayed attendance counts', () {
      expect(
        guardianAttendanceSummarySpeechText(
          present: 18,
          absent: 2,
          late: 1,
          excused: 1,
        ),
        'Attendance summary. Present: 18. Absent: 2. Late: 1. Excused: 1.',
      );
    });

    test('reads an attendance history row without adding extra information', () {
      final text = guardianAttendanceRecordSpeechText({
        'attendanceDate': '2026-12-03',
        'status': 'absent',
        'reason': 'Medical appointment',
        'studentId': 'not-read-aloud',
      });

      expect(text, contains('Attendance on 2026-12-03: absent.'));
      expect(text, contains('Medical appointment'));
      expect(text, isNot(contains('not-read-aloud')));
    });
  });
}
