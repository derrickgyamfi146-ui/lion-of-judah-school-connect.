import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/data/school_cache_repository.dart';

void main() {
  group('SchoolClassRecord', () {
    test('parses class and stream fields from authorized cache rows', () {
      final record = SchoolClassRecord.fromMap({
        'id': 'class-1',
        'school_id': 'school-1',
        'name': 'Primary 4',
        'level': 'Primary',
        'stream_name': 'A',
        'academic_year_id': 'year-1',
        'is_active': 1,
        'updated_at': '2026-12-02T07:00:00Z',
      });

      expect(record.id, 'class-1');
      expect(record.name, 'Primary 4');
      expect(record.streamName, 'A');
      expect(record.isActive, isTrue);
      expect(record.toMap()['school_id'], 'school-1');
    });

    test('recognizes inactive classes', () {
      final record = SchoolClassRecord.fromMap({
        'id': 'class-2',
        'school_id': 'school-1',
        'name': 'Primary 3',
        'is_active': 0,
        'updated_at': '2026-12-02T07:00:00Z',
      });

      expect(record.isActive, isFalse);
    });
  });

  group('CachedStudentRecord', () {
    test('parses class assignment and student status', () {
      final record = CachedStudentRecord.fromMap({
        'id': 'student-1',
        'school_id': 'school-1',
        'admission_number': 'LOJ-001',
        'display_name': 'Sample Student',
        'class_id': 'class-1',
        'student_status': 'active',
        'updated_at': '2026-12-02T07:00:00Z',
      });

      expect(record.admissionNumber, 'LOJ-001');
      expect(record.classId, 'class-1');
      expect(record.studentStatus, 'active');
      expect(record.toMap()['display_name'], 'Sample Student');
    });

    test('defaults older cache rows to active status', () {
      final record = CachedStudentRecord.fromMap({
        'id': 'student-2',
        'school_id': 'school-1',
        'admission_number': 'LOJ-002',
        'display_name': 'Another Student',
        'updated_at': '2026-12-02T07:00:00Z',
      });

      expect(record.studentStatus, 'active');
      expect(record.classId, isNull);
    });
  });
}
