import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/data/attendance_repository.dart';

void main() {
  group('AttendanceDraftRecord', () {
    test('parses a pending attendance record and allows local correction', () {
      final record = AttendanceDraftRecord.fromMap({
        'id': 'attendance-1',
        'student_id': 'student-1',
        'status': 'absent',
        'attendance_date': '2026-12-02',
        'sync_state': 'pending',
        'reason': 'Sick',
        'server_record_id': 'remote-attendance-1',
      });

      expect(record.status, AttendanceStatus.absent);
      expect(record.reason, 'Sick');
      expect(record.serverRecordId, 'remote-attendance-1');
      expect(record.canEditLocally, isTrue);
    });

    test('does not allow local correction after synchronization', () {
      final record = AttendanceDraftRecord.fromMap({
        'id': 'attendance-2',
        'student_id': 'student-2',
        'status': 'present',
        'attendance_date': '2026-12-02',
        'sync_state': 'synced',
        'reason': null,
      });

      expect(record.canEditLocally, isFalse);
    });

    test('rejects an unknown stored attendance status', () {
      expect(
        () => AttendanceDraftRecord.fromMap({
          'id': 'attendance-3',
          'student_id': 'student-3',
          'status': 'unknown',
          'attendance_date': '2026-12-02',
          'sync_state': 'pending',
          'reason': null,
        }),
        throwsFormatException,
      );
    });
  });
}
