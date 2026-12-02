import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/data/attendance_sync_coordinator.dart';

void main() {
  group('attendanceOperationFromOutboxRow', () {
    test('converts local payload to API fields without sending local actor ID', () {
      final operation = attendanceOperationFromOutboxRow({
        'operation_id': '10000000-0000-4000-8000-000000000071',
        'actor_user_id': 'local-user-id',
        'created_at_device': '2026-12-01T08:00:00.000Z',
        'payload_json': '''
          {
            "school_id": "10000000-0000-4000-8000-000000000001",
            "student_id": "10000000-0000-4000-8000-000000000051",
            "class_id": "10000000-0000-4000-8000-000000000041",
            "attendance_date": "2026-12-01",
            "status": "present",
            "reason": null,
            "created_at_device": "2026-12-01T08:00:00.000Z"
          }
        ''',
      });

      expect(operation['operationId'], '10000000-0000-4000-8000-000000000071');
      expect(operation['studentId'], '10000000-0000-4000-8000-000000000051');
      expect(operation['classId'], '10000000-0000-4000-8000-000000000041');
      expect(operation['attendanceDate'], '2026-12-01');
      expect(operation['status'], 'present');
      expect(operation['deviceRecordedAt'], '2026-12-01T08:00:00.000Z');
      expect(operation.containsKey('actorUserId'), isFalse);
      expect(operation.containsKey('actor_user_id'), isFalse);
    });

    test('keeps the optional reason when present', () {
      final operation = attendanceOperationFromOutboxRow({
        'operation_id': '10000000-0000-4000-8000-000000000071',
        'created_at_device': '2026-12-01T08:00:00.000Z',
        'payload_json': '''
          {
            "student_id": "10000000-0000-4000-8000-000000000051",
            "class_id": "10000000-0000-4000-8000-000000000041",
            "attendance_date": "2026-12-01",
            "status": "excused",
            "reason": "Medical appointment"
          }
        ''',
      });

      expect(operation['reason'], 'Medical appointment');
      expect(operation['deviceRecordedAt'], '2026-12-01T08:00:00.000Z');
    });

    test('does not discard an incomplete local outbox item', () {
      expect(
        () => attendanceOperationFromOutboxRow({
          'operation_id': '10000000-0000-4000-8000-000000000071',
          'payload_json': '{"status":"present"}',
        }),
        throwsA(isA<AttendanceSyncException>()),
      );
    });
  });
}
