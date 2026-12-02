import 'local_database.dart';

/// Reads device-local timetable and calendar entries.
/// This repository never inserts example or fictional school records.
class TimetableCalendarPreviewRepository {
  TimetableCalendarPreviewRepository({LocalDatabase? localDatabase})
      : _localDatabase = localDatabase ?? LocalDatabase.instance;

  final LocalDatabase _localDatabase;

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
}
