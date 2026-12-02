import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:lion_of_judah_school_connect/data/local_database.dart';
import 'package:lion_of_judah_school_connect/data/timetable_calendar_preview_repository.dart';

void main() {
  late Database database;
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
    repository = TimetableCalendarPreviewRepository(
      localDatabase: LocalDatabase.forTesting(database),
    );
  });

  tearDown(() async {
    await database.close();
  });

  test('loads empty timetable and calendar without inserting examples', () async {
    expect(await repository.loadLessons(), isEmpty);
    expect(await repository.loadEvents(), isEmpty);

    expect(
      (await database.rawQuery(
        'SELECT COUNT(*) AS count FROM preview_timetable_lessons',
      )).single['count'],
      0,
    );
    expect(
      (await database.rawQuery(
        'SELECT COUNT(*) AS count FROM preview_calendar_events',
      )).single['count'],
      0,
    );
  });
}
