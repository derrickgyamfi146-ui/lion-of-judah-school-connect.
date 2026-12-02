import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:lion_of_judah_school_connect/data/local_database.dart';
import 'package:lion_of_judah_school_connect/data/timetable_calendar_preview_repository.dart';

void main() {
  late Database database;
  late LocalDatabase localDatabase;
  late TimetableCalendarPreviewRepository repository;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await database.execute('''
      CREATE TABLE preview_timetable_lessons (
        id TEXT PRIMARY KEY,
        subject TEXT NOT NULL,
        school_class TEXT NOT NULL,
        teacher TEXT NOT NULL,
        day TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE preview_calendar_events (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        event_date TEXT NOT NULL,
        details TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    localDatabase = LocalDatabase.forTesting(database);
    repository = TimetableCalendarPreviewRepository(
      localDatabase: localDatabase,
    );
  });

  tearDown(() async {
    await database.close();
  });

  test('saves and reloads timetable lessons', () async {
    await repository.addLesson(
      subject: 'Mathematics',
      schoolClass: 'JHS 1',
      teacher: 'Teacher A',
      day: 'Monday',
      start: '8:00',
      end: '8:40',
    );

    final rows = await repository.loadLessons();
    expect(rows, hasLength(1));
    expect(rows.single['subject'], 'Mathematics');
    expect(rows.single['school_class'], 'JHS 1');
  });

  test('saves and reloads calendar events', () async {
    await repository.addEvent(
      title: 'Sports Day',
      date: DateTime(2027, 4, 12),
      details: 'Annual sports event',
    );

    final rows = await repository.loadEvents();
    expect(rows, hasLength(1));
    expect(rows.single['title'], 'Sports Day');
    expect(DateTime.parse(rows.single['event_date']! as String).day, 12);
  });

  test('seeds fictional examples only once and preserves user edits', () async {
    await repository.seedExamplesIfEmpty();
    final initialLessons = await repository.loadLessons();
    expect(initialLessons, hasLength(4));

    await repository.addLesson(
      subject: 'ICT',
      schoolClass: 'JHS 2',
      teacher: 'Teacher B',
      day: 'Friday',
      start: '11:00',
      end: '11:40',
    );
    await repository.seedExamplesIfEmpty();

    expect(await repository.loadLessons(), hasLength(5));
    expect(await repository.loadEvents(), hasLength(3));
  });
}
