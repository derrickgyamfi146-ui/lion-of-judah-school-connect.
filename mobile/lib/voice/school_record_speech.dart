/// Read-aloud text builders for data the guardian dashboard already displays.
/// These functions do not fetch, expand or authorize any additional records.
String guardianInvoiceSpeechText(
  Map<String, Object?> invoice, {
  required String Function(Object?) formatMoney,
}) {
  final invoiceNumber = _speechValue(invoice['invoiceNumber'], 'Fee invoice');
  final description = _speechValue(invoice['description'], '');
  final dueDate = _speechValue(invoice['dueDate'], '');

  final parts = <String>[
    'Fee invoice $invoiceNumber.',
    if (description.isNotEmpty) description,
    'Amount due: ${formatMoney(invoice['amountDuePesewas'])}.',
    'Amount paid: ${formatMoney(invoice['amountPaidPesewas'])}.',
    'Remaining balance: ${formatMoney(invoice['balancePesewas'])}.',
    if (dueDate.isNotEmpty) 'Due date: $dueDate.',
  ];
  return parts.join(' ');
}

String guardianResultSpeechText(Map<String, Object?> result) {
  final subject = _speechValue(result['subjectName'], 'Subject');
  final assessment = _speechValue(result['assessmentName'], 'Assessment');
  final term = _speechValue(result['termName'], 'Term');
  final comment = _speechValue(result['teacherComment'], '');
  final score = double.tryParse(result['score']?.toString() ?? '');
  final maximum = double.tryParse(result['maximumScore']?.toString() ?? '');
  final validScore = score != null &&
      maximum != null &&
      score.isFinite &&
      maximum.isFinite &&
      maximum > 0 &&
      score >= 0 &&
      score <= maximum;

  final parts = <String>[
    '$subject. $assessment. $term.',
    if (validScore)
      'Score: ${score.toStringAsFixed(2)} out of ${maximum.toStringAsFixed(2)}. '
          'Percentage: ${(score / maximum * 100).toStringAsFixed(1)} percent.'
    else
      'Score details are unavailable. Please contact the school.',
    if (comment.isNotEmpty) 'Teacher comment: $comment',
  ];
  return parts.join(' ');
}

String guardianAttendanceSummarySpeechText({
  required int present,
  required int absent,
  required int late,
  required int excused,
}) =>
    'Attendance summary. Present: $present. Absent: $absent. '
    'Late: $late. Excused: $excused.';

String guardianAttendanceRecordSpeechText(Map<String, Object?> record) {
  final status = _speechValue(record['status'], 'Attendance status unavailable');
  final date = _speechValue(record['attendanceDate'], 'Date unavailable');
  final reason = _speechValue(record['reason'], '');
  return 'Attendance on $date: $status.'
      '${reason.isEmpty ? '' : ' Reason: $reason'}';
}

String _speechValue(Object? value, String fallback) {
  if (value is! String) return fallback;
  return value.trim().isEmpty ? fallback : value.trim();
}
