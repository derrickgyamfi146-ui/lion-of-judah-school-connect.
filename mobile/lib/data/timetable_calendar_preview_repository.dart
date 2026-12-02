import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'local_database.dart';

/// Persists fictional timetable/calendar preview content separately from
/// authorized school records, caches and the synchronization outbox.
class TimetableCalendarPreviewRepository {
  TimetableCalendarPreviewRepository({LocalDatabase? localDatabase})
      : _localDatabase = localDatabase ?? LocalDatabase.instance;

  final LocalDatabase _localDatabase;
  static const _uuid = Uuid();

  Future<List<Map<String, Object?>>> loadLessons() async {
    final db = await _localDatabase.database;
    return db.query(
      'preview_timetable_lessons',
      orderBy: 'day, start_time, subject',
    );
  }

  Future<List<Map<String, Object?>>> loadEvents() async {
    final db = await _localDatabase.database;
    return db.query(
      'preview_calendar_events',
      orderBy: 'event_date, title',
    );
  }

  Future<void> addLesson({
    required String subject,
    required String schoolClass,
    required String teacher,
    required String day,
    required String start,
    required String end,
  }) async {
    final db = await _localDatabase.database;
    await db.insert('preview_timetable_lessons', {
      'id': _uuid.v4(),
      'subject': subject.trim(),
      'school_class': schoolClass,
      'teacher': teacher.trim(),
      'day': day,
      'start_time': start.trim(),
      'end_time': end.trim(),
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> addEvent({
    required String title,
    required DateTime date,
    required String details,
  }) async {
    final db = await _localDatabase.database;
    await db.insert('preview_calendar_events', {
      'id': _uuid.v4(),
      'title': title.trim(),
      'event_date': DateTime(date.year, date.month, date.day)
          .toIso8601String(),
      'details': details.trim(),
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Seeds clearly fictional examples once, only when both preview tables
  /// are empty. Existing user edits are never overwritten.
  Future<void> seedExamplesIfEmpty() async {
    final db = await _localDatabase.database;
    await db.transaction((txn) async {
      final lessonCount = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT COUNT(*) FROM preview_timetable_lessons',
          )) ??
          0;
      final eventCount = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT COUNT(*) FROM preview_calendar_events',
          )) ??
          0;
      if (lessonCount == 0 && eventCount == 0) {
        final now = DateTime.now().toUtc().toIso8601String();
        final lessons = [
          ['Mathematics', 'JHS 1', 'Mr. Mensah', 'Monday', '8:00', '8:40'],
          ['English Language', 'JHS 1', 'Mrs. Owusu', 'Monday', '8:40', '9:20'],
          ['Integrated Science', 'JHS 1', 'Mr. Boateng', 'Tuesday', '9:20', '10:00'],
          ['Social Studies', 'JHS 2', 'Mrs. Asare', 'Monday', '10:20', '11:00'],
        ];
        for (final lesson in lessons) {
          await txn.insert('preview_timetable_lessons', {
            'id': _uuid.v4(),
            'subject': lesson[0],
            'school_class': lesson[1],
            'teacher': lesson[2],
            'day': lesson[3],
            'start_time': lesson[4],
            'end_time': lesson[5],
            'created_at': now,
          });
        }
        final events = [
          ['Term begins', '2027-01-05T00:00:00.000', 'First day of the new term'],
          ['Mid-term break', '2027-02-15T00:00:00.000', 'School closes for the break'],
          ['End-of-term examinations', '2027-03-22T00:00:00.000', 'Examination week'],
        ];
        for (final event in events) {
          await txn.insert('preview_calendar_events', {
            'id': _uuid.v4(),
            'title': event[0],
            'event_date': event[1],
            'details': event[2],
            'created_at': now,
          });
        }
      }
    });
  }
}
