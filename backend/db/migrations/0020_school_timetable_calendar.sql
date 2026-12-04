-- Real school timetable entries and calendar events.
BEGIN;

CREATE TABLE IF NOT EXISTS school_timetable_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  academic_year_id uuid NOT NULL,
  class_id uuid NOT NULL,
  subject_id uuid NOT NULL,
  teacher_user_id uuid,
  weekday smallint NOT NULL CHECK (weekday BETWEEN 1 AND 7),
  starts_at time NOT NULL,
  ends_at time NOT NULL,
  room text NOT NULL DEFAULT '' CHECK (length(room) <= 80),
  created_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_at > starts_at),
  FOREIGN KEY (school_id, academic_year_id)
    REFERENCES academic_years(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, class_id)
    REFERENCES school_classes(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, subject_id)
    REFERENCES subjects(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, teacher_user_id, (('teacher')::text))
    REFERENCES school_memberships(school_id, user_id, role) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, created_by)
    REFERENCES school_memberships(school_id, user_id) ON DELETE RESTRICT,
  UNIQUE (school_id, id)
);

CREATE INDEX IF NOT EXISTS idx_timetable_school_class_day
  ON school_timetable_entries(school_id, class_id, weekday, starts_at);

CREATE TABLE IF NOT EXISTS school_calendar_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES schools(id) ON DELETE RESTRICT,
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 2 AND 160),
  description text NOT NULL DEFAULT '' CHECK (length(description) <= 4000),
  event_date date NOT NULL,
  end_date date,
  audience text NOT NULL DEFAULT 'all'
    CHECK (audience IN ('all','students','parents','staff')),
  status text NOT NULL DEFAULT 'published'
    CHECK (status IN ('draft','published','cancelled')),
  created_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (end_date IS NULL OR end_date >= event_date),
  FOREIGN KEY (school_id, created_by)
    REFERENCES school_memberships(school_id, user_id) ON DELETE RESTRICT,
  UNIQUE (school_id, id)
);

CREATE INDEX IF NOT EXISTS idx_calendar_school_date
  ON school_calendar_events(school_id, event_date, status);

COMMIT;
