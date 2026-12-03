import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Local-first database foundation.
///
/// This database stores only data downloaded for the signed-in user and
/// locally queued work. It is not a substitute for server-side authorization.
class LocalDatabase {
  LocalDatabase._() : _databasePath = null;

  /// Creates an instance backed by a supplied database for isolated tests.
  LocalDatabase.forTesting(Database database)
      : _database = database,
        _databasePath = null;

  /// Opens the real schema in a caller-selected, isolated database file.
  /// Never point this test-only constructor at the production database path.
  LocalDatabase.forTestingAtPath(String databasePath)
      : _databasePath = databasePath;

  final String? _databasePath;

  static final LocalDatabase instance = LocalDatabase._();
  static const int schemaVersion = 16;

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final basePath = await getDatabasesPath();
    final productionPath = p.join(basePath, 'lion_school_connect.db');
    if (_databasePath != null &&
        p.normalize(p.absolute(_databasePath!)) ==
            p.normalize(p.absolute(productionPath))) {
      throw StateError(
        'A test database must use a separate file, not the production database path.',
      );
    }
    final dbPath = _databasePath ?? productionPath;
    _database = await openDatabase(
      dbPath,
      version: schemaVersion,
      onCreate: _createSchema,
      onUpgrade: _upgrade,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );
    return _database!;
  }

  Future<void> _createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE cached_students (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        admission_number TEXT NOT NULL,
        display_name TEXT NOT NULL,
        class_id TEXT,
        student_status TEXT NOT NULL DEFAULT 'active',
        updated_at TEXT NOT NULL,
        UNIQUE(school_id, admission_number)
      )
    ''');

    await db.execute('''
      CREATE TABLE cached_classes (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        name TEXT NOT NULL,
        level TEXT,
        stream_name TEXT,
        academic_year_id TEXT,
        is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0, 1)),
        updated_at TEXT NOT NULL,
        UNIQUE(school_id, name, stream_name)
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_cached_classes_school_active
      ON cached_classes(school_id, is_active, name)
    ''');

    await db.execute('''
      CREATE TABLE attendance_drafts (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        student_id TEXT NOT NULL,
        class_id TEXT NOT NULL,
        attendance_date TEXT NOT NULL,
        status TEXT NOT NULL CHECK(status IN ('present', 'absent', 'late', 'excused')),
        reason TEXT,
        operation_id TEXT NOT NULL UNIQUE,
        server_record_id TEXT,
        sync_state TEXT NOT NULL DEFAULT 'pending'
          CHECK(sync_state IN ('pending', 'synced', 'failed', 'conflict')),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_outbox (
        operation_id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        actor_user_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation_type TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        schema_version INTEGER NOT NULL,
        created_at_device TEXT NOT NULL,
        sync_state TEXT NOT NULL DEFAULT 'pending'
          CHECK(sync_state IN ('pending', 'synced', 'failed', 'conflict')),
        retry_count INTEGER NOT NULL DEFAULT 0,
        last_error TEXT
      )
    ''');

    await db.execute('''
      CREATE UNIQUE INDEX idx_attendance_unique_student_day
      ON attendance_drafts(school_id, student_id, class_id, attendance_date)
    ''');

    await db.execute('''
      CREATE INDEX idx_sync_outbox_state
      ON sync_outbox(sync_state, created_at_device)
    ''');

    await db.execute('''
      CREATE INDEX idx_attendance_school_student_date
      ON attendance_drafts(school_id, student_id, attendance_date)
    ''');

    await db.execute('''
      CREATE TABLE app_metadata (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');


    await db.execute('''
      CREATE TABLE cached_fee_invoices (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        student_id TEXT NOT NULL,
        invoice_number TEXT NOT NULL,
        description TEXT NOT NULL,
        amount_due_pesewas INTEGER NOT NULL CHECK(amount_due_pesewas > 0),
        amount_paid_pesewas INTEGER NOT NULL DEFAULT 0 CHECK(amount_paid_pesewas >= 0),
        balance_pesewas INTEGER NOT NULL CHECK(balance_pesewas >= 0),
        currency TEXT NOT NULL DEFAULT 'GHS' CHECK(currency = 'GHS'),
        status TEXT NOT NULL CHECK(status IN ('draft', 'issued', 'void')),
        due_date TEXT,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_cached_fee_invoices_school_student
      ON cached_fee_invoices(school_id, student_id, status)
    ''');
    await db.execute('''
      CREATE TABLE fee_payment_drafts (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        invoice_id TEXT NOT NULL,
        amount_paid_pesewas INTEGER NOT NULL CHECK(amount_paid_pesewas > 0),
        payment_method TEXT NOT NULL CHECK(payment_method IN ('cash', 'bank_transfer', 'mobile_money_manual', 'cheque', 'other')),
        reference_note TEXT,
        operation_id TEXT NOT NULL UNIQUE,
        receipt_number TEXT,
        received_at_device TEXT NOT NULL,
        sync_state TEXT NOT NULL DEFAULT 'pending'
          CHECK(sync_state IN ('pending', 'synced', 'failed', 'conflict')),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_fee_payment_drafts_school_sync
      ON fee_payment_drafts(school_id, sync_state, created_at)
    ''');

    await db.execute('''
      CREATE TABLE cached_communications (
        user_id TEXT NOT NULL,
        school_id TEXT NOT NULL,
        resource TEXT NOT NULL CHECK(resource IN ('announcements', 'homework')),
        payload_json TEXT NOT NULL,
        fetched_at TEXT NOT NULL,
        PRIMARY KEY(user_id, school_id, resource)
      )
    ''');
    await db.execute('''
      CREATE TABLE cached_guardian_data (
        user_id TEXT NOT NULL,
        school_id TEXT NOT NULL,
        resource TEXT NOT NULL CHECK(resource IN ('children', 'invoices')),
        payload_json TEXT NOT NULL,
        fetched_at TEXT NOT NULL,
        PRIMARY KEY(user_id, school_id, resource)
      )
    ''');

    await db.execute('''
      CREATE TABLE student_result_drafts (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        actor_user_id TEXT NOT NULL,
        student_id TEXT NOT NULL,
        class_id TEXT NOT NULL,
        subject_id TEXT NOT NULL,
        term_id TEXT NOT NULL,
        assessment_name TEXT NOT NULL,
        score REAL NOT NULL CHECK(score >= 0),
        maximum_score REAL NOT NULL CHECK(maximum_score > 0 AND score <= maximum_score),
        teacher_comment TEXT NOT NULL DEFAULT '',
        result_status TEXT NOT NULL CHECK(result_status IN ('draft', 'published')),
        operation_id TEXT NOT NULL UNIQUE,
        server_result_id TEXT,
        sync_state TEXT NOT NULL DEFAULT 'pending'
          CHECK(sync_state IN ('pending', 'synced', 'failed', 'conflict')),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_student_result_drafts_sync
      ON student_result_drafts(school_id, actor_user_id, sync_state, created_at)
    ''');
    await db.execute('''
      CREATE TABLE cached_result_entry_options (
        user_id TEXT NOT NULL,
        school_id TEXT NOT NULL,
        class_key TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        fetched_at TEXT NOT NULL,
        PRIMARY KEY(user_id, school_id, class_key)
      )
    ''');


    // Fictional preview data is isolated from school-owned records.
    await db.execute('''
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
    await db.execute('''
      CREATE TABLE preview_homework_assignments (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        subject TEXT NOT NULL,
        school_class TEXT NOT NULL,
        due_date TEXT NOT NULL,
        instructions TEXT NOT NULL DEFAULT '',
        is_done INTEGER NOT NULL DEFAULT 0 CHECK(is_done IN (0, 1)),
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE preview_calendar_events (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        event_date TEXT NOT NULL,
        details TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE encrypted_student_registration_drafts (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        actor_user_id TEXT NOT NULL,
        operation_id TEXT NOT NULL UNIQUE,
        encrypted_payload TEXT NOT NULL,
        nonce TEXT NOT NULL,
        mac TEXT NOT NULL,
        created_at TEXT NOT NULL,
        sync_state TEXT NOT NULL DEFAULT 'pending'
          CHECK(sync_state IN ('pending', 'accepted', 'needs_review'))
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_encrypted_student_drafts_actor
      ON encrypted_student_registration_drafts(school_id, actor_user_id, sync_state, created_at)
    ''');

    await db.execute('''
      CREATE TABLE preview_communication_items (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        body TEXT NOT NULL,
        language TEXT NOT NULL CHECK(language IN ('English', 'Twi')),
        item_type TEXT NOT NULL CHECK(item_type IN ('notice', 'draft')),
        created_at TEXT NOT NULL
      )
    ''');

    await db.insert('app_metadata', {
      'key': 'schema_version',
      'value': version.toString(),
    });
  }

  Future<void> _upgrade(Database db, int oldVersion, int newVersion) async {
    // Migrations are additive. Never delete user data as an upgrade shortcut.
    if (oldVersion < 2 && newVersion >= 2) {
      // Development preview only: no production attendance data exists yet.
      await db.execute('''
        CREATE UNIQUE INDEX idx_attendance_unique_student_day
        ON attendance_drafts(school_id, student_id, class_id, attendance_date)
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '2'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    if (oldVersion < 3 && newVersion >= 3) {
      await db.execute('''
        CREATE TABLE cached_classes (
          id TEXT PRIMARY KEY,
          school_id TEXT NOT NULL,
          name TEXT NOT NULL,
          level TEXT,
          stream_name TEXT,
          academic_year_id TEXT,
          is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0, 1)),
          updated_at TEXT NOT NULL,
          UNIQUE(school_id, name, stream_name)
        )
      ''');
      await db.execute('''
        CREATE INDEX idx_cached_classes_school_active
        ON cached_classes(school_id, is_active, name)
      ''');
      await db.execute("""
        ALTER TABLE cached_students
        ADD COLUMN student_status TEXT NOT NULL DEFAULT 'active'
      """);
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '3'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    if (oldVersion < 4 && newVersion >= 4) {
      await db.execute('''
        ALTER TABLE attendance_drafts
        ADD COLUMN server_record_id TEXT
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '4'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    if (oldVersion < 5 && newVersion >= 5) {
      // Keep historical rows intact. The repository prevents new duplicate
      // daily entries; the server enforces the authoritative unique rule.
      await db.execute('''
        CREATE INDEX IF NOT EXISTS idx_attendance_school_student_date
        ON attendance_drafts(school_id, student_id, attendance_date)
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '5'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    if (oldVersion < 6 && newVersion >= 6) {
      await db.execute('''
        CREATE TABLE cached_fee_invoices (
          id TEXT PRIMARY KEY,
          school_id TEXT NOT NULL,
          student_id TEXT NOT NULL,
          invoice_number TEXT NOT NULL,
          description TEXT NOT NULL,
          amount_due_pesewas INTEGER NOT NULL CHECK(amount_due_pesewas > 0),
          amount_paid_pesewas INTEGER NOT NULL DEFAULT 0 CHECK(amount_paid_pesewas >= 0),
          balance_pesewas INTEGER NOT NULL CHECK(balance_pesewas >= 0),
          currency TEXT NOT NULL DEFAULT 'GHS' CHECK(currency = 'GHS'),
          status TEXT NOT NULL CHECK(status IN ('draft', 'issued', 'void')),
          due_date TEXT,
          updated_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE INDEX idx_cached_fee_invoices_school_student
        ON cached_fee_invoices(school_id, student_id, status)
      ''');
      await db.execute('''
        CREATE TABLE fee_payment_drafts (
          id TEXT PRIMARY KEY,
          school_id TEXT NOT NULL,
          invoice_id TEXT NOT NULL,
          amount_paid_pesewas INTEGER NOT NULL CHECK(amount_paid_pesewas > 0),
          payment_method TEXT NOT NULL CHECK(payment_method IN ('cash', 'bank_transfer', 'mobile_money_manual', 'cheque', 'other')),
          reference_note TEXT,
          operation_id TEXT NOT NULL UNIQUE,
          received_at_device TEXT NOT NULL,
          sync_state TEXT NOT NULL DEFAULT 'pending'
            CHECK(sync_state IN ('pending', 'synced', 'failed', 'conflict')),
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE INDEX idx_fee_payment_drafts_school_sync
        ON fee_payment_drafts(school_id, sync_state, created_at)
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '6'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    if (oldVersion < 7 && newVersion >= 7) {
      await db.execute('ALTER TABLE fee_payment_drafts ADD COLUMN receipt_number TEXT');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '7'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    if (oldVersion < 8 && newVersion >= 8) {
      await db.execute('''
        CREATE TABLE cached_communications (
          school_id TEXT NOT NULL,
          resource TEXT NOT NULL CHECK(resource IN ('announcements', 'homework')),
          payload_json TEXT NOT NULL,
          fetched_at TEXT NOT NULL,
          PRIMARY KEY(school_id, resource)
        )
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '8'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    if (oldVersion < 9 && newVersion >= 9) {
      // Discard v8 school-only communication snapshots: they were not scoped
      // to an account and must never be shown after an account switch.
      await db.execute('DROP TABLE IF EXISTS cached_communications');
      await db.execute('''
        CREATE TABLE cached_communications (
          user_id TEXT NOT NULL,
          school_id TEXT NOT NULL,
          resource TEXT NOT NULL CHECK(resource IN ('announcements', 'homework')),
          payload_json TEXT NOT NULL,
          fetched_at TEXT NOT NULL,
          PRIMARY KEY(user_id, school_id, resource)
        )
      ''');
      await db.execute('''
        CREATE TABLE cached_guardian_data (
          user_id TEXT NOT NULL,
          school_id TEXT NOT NULL,
          resource TEXT NOT NULL CHECK(resource IN ('children', 'invoices')),
          payload_json TEXT NOT NULL,
          fetched_at TEXT NOT NULL,
          PRIMARY KEY(user_id, school_id, resource)
        )
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '9'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    if (oldVersion < 10 && newVersion >= 10) {
      await db.execute('''
        CREATE TABLE student_result_drafts (
          id TEXT PRIMARY KEY,
          school_id TEXT NOT NULL,
          actor_user_id TEXT NOT NULL,
          student_id TEXT NOT NULL,
          class_id TEXT NOT NULL,
          subject_id TEXT NOT NULL,
          term_id TEXT NOT NULL,
          assessment_name TEXT NOT NULL,
          score REAL NOT NULL CHECK(score >= 0),
          maximum_score REAL NOT NULL CHECK(maximum_score > 0 AND score <= maximum_score),
          teacher_comment TEXT NOT NULL DEFAULT '',
          result_status TEXT NOT NULL CHECK(result_status IN ('draft', 'published')),
          operation_id TEXT NOT NULL UNIQUE,
          server_result_id TEXT,
          sync_state TEXT NOT NULL DEFAULT 'pending'
            CHECK(sync_state IN ('pending', 'synced', 'failed', 'conflict')),
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE INDEX idx_student_result_drafts_sync
        ON student_result_drafts(school_id, actor_user_id, sync_state, created_at)
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '10'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    if (oldVersion < 11 && newVersion >= 11) {
      await db.execute('''
        CREATE TABLE cached_result_entry_options (
          user_id TEXT NOT NULL,
          school_id TEXT NOT NULL,
          class_key TEXT NOT NULL,
          payload_json TEXT NOT NULL,
          fetched_at TEXT NOT NULL,
          PRIMARY KEY(user_id, school_id, class_key)
        )
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '11'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }


    if (oldVersion < 12 && newVersion >= 12) {
      // These tables contain synthetic preview data only; never mix them
      // with school-scoped caches or synchronization outbox records.
      await db.execute('''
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
      await db.execute('''
        CREATE TABLE preview_calendar_events (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          event_date TEXT NOT NULL,
          details TEXT NOT NULL DEFAULT '',
          created_at TEXT NOT NULL
        )
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '12'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    if (oldVersion < 13 && newVersion >= 13) {
      // Synthetic homework examples stay device-only and never enter sync.
      await db.execute('''
        CREATE TABLE preview_homework_assignments (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          subject TEXT NOT NULL,
          school_class TEXT NOT NULL,
          due_date TEXT NOT NULL,
          instructions TEXT NOT NULL DEFAULT '',
          is_done INTEGER NOT NULL DEFAULT 0 CHECK(is_done IN (0, 1)),
          created_at TEXT NOT NULL
        )
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '13'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }


    if (oldVersion < 14 && newVersion >= 14) {
      await db.execute('''
        CREATE TABLE preview_communication_items (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          body TEXT NOT NULL,
          language TEXT NOT NULL CHECK(language IN ('English', 'Twi')),
          item_type TEXT NOT NULL CHECK(item_type IN ('notice', 'draft')),
          created_at TEXT NOT NULL
        )
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '14'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }


    if (oldVersion < 15 && newVersion >= 15) {
      // Remove only the exact built-in examples inserted by earlier preview
      // screens. Do not clear user-created drafts or unrelated local records.
      await db.delete(
        'preview_timetable_lessons',
        where: "subject = ? AND school_class = ? AND teacher = ? AND day = ? AND start_time = ? AND end_time = ?",
        whereArgs: ['Mathematics', 'JHS 1', 'Mr. Mensah', 'Monday', '8:00', '8:40'],
      );
      await db.delete(
        'preview_timetable_lessons',
        where: "subject = ? AND school_class = ? AND teacher = ? AND day = ? AND start_time = ? AND end_time = ?",
        whereArgs: ['English Language', 'JHS 1', 'Mrs. Owusu', 'Monday', '8:40', '9:20'],
      );
      await db.delete(
        'preview_timetable_lessons',
        where: "subject = ? AND school_class = ? AND teacher = ? AND day = ? AND start_time = ? AND end_time = ?",
        whereArgs: ['Integrated Science', 'JHS 1', 'Mr. Boateng', 'Tuesday', '9:20', '10:00'],
      );
      await db.delete(
        'preview_timetable_lessons',
        where: "subject = ? AND school_class = ? AND teacher = ? AND day = ? AND start_time = ? AND end_time = ?",
        whereArgs: ['Social Studies', 'JHS 2', 'Mrs. Asare', 'Monday', '10:20', '11:00'],
      );
      await db.delete(
        'preview_calendar_events',
        where: 'title = ? AND event_date = ? AND details = ?',
        whereArgs: ['Term begins', '2027-01-05T00:00:00.000', 'First day of the new term'],
      );
      await db.delete(
        'preview_calendar_events',
        where: 'title = ? AND event_date = ? AND details = ?',
        whereArgs: ['Mid-term break', '2027-02-15T00:00:00.000', 'School closes for the break'],
      );
      await db.delete(
        'preview_calendar_events',
        where: 'title = ? AND event_date = ? AND details = ?',
        whereArgs: ['End-of-term examinations', '2027-03-22T00:00:00.000', 'Examination week'],
      );
      await db.delete(
        'preview_homework_assignments',
        where: 'title = ? AND subject = ? AND school_class = ? AND instructions = ?',
        whereArgs: ['Write a short composition', 'English Language', 'JHS 1', 'Write about your favourite school subject.'],
      );
      await db.delete(
        'preview_homework_assignments',
        where: 'title = ? AND subject = ? AND school_class = ? AND instructions = ?',
        whereArgs: ['Practise fractions', 'Mathematics', 'JHS 1', 'Complete five practice questions in your exercise book.'],
      );
      await db.delete(
        'preview_communication_items',
        where: "item_type = 'notice' AND title = ? AND body = ?",
        whereArgs: ['Parent meeting', 'A parent meeting is planned for Friday at 2:00 pm. Please confirm the date with the school office.'],
      );
      await db.delete(
        'preview_communication_items',
        where: "item_type = 'notice' AND title = ? AND body = ?",
        whereArgs: ['Awofo nhyiam', 'Wɔahyɛ awofo nhyiam ama Fida awia 2:00. Yɛsrɛ mo, monhwɛ da no mu den wɔ sukuu adwumayɛbea.'],
      );
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '15'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    if (oldVersion < 16 && newVersion >= 16) {
      await db.execute('''
        CREATE TABLE encrypted_student_registration_drafts (
          id TEXT PRIMARY KEY,
          school_id TEXT NOT NULL,
          actor_user_id TEXT NOT NULL,
          operation_id TEXT NOT NULL UNIQUE,
          encrypted_payload TEXT NOT NULL,
          nonce TEXT NOT NULL,
          mac TEXT NOT NULL,
          created_at TEXT NOT NULL,
          sync_state TEXT NOT NULL DEFAULT 'pending'
            CHECK(sync_state IN ('pending', 'accepted', 'needs_review'))
        )
      ''');
      await db.execute('''
        CREATE INDEX idx_encrypted_student_drafts_actor
        ON encrypted_student_registration_drafts(school_id, actor_user_id, sync_state, created_at)
      ''');
      await db.insert(
        'app_metadata',
        {'key': 'schema_version', 'value': '16'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
