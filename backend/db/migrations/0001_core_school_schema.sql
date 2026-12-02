-- Core school directory and academic structure.
-- PostgreSQL 15+. Apply only to a disposable development database until
-- the trusted API authentication and row-level authorization layer exists.
BEGIN;

CREATE TABLE IF NOT EXISTS schools (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 2 AND 180),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended','closed')),
  locale text NOT NULL DEFAULT 'en-GH',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS user_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  identity_subject text NOT NULL UNIQUE,
  display_name text NOT NULL CHECK (length(trim(display_name)) BETWEEN 1 AND 160),
  account_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS school_memberships (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES schools(id) ON DELETE RESTRICT,
  user_id uuid NOT NULL REFERENCES user_accounts(id) ON DELETE RESTRICT,
  role text NOT NULL CHECK (role IN ('school_admin','teacher','guardian','student','staff')),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended','revoked')),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, user_id),
  UNIQUE (school_id, id),
  UNIQUE (school_id, user_id, role)
);

CREATE TABLE IF NOT EXISTS academic_years (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES schools(id) ON DELETE RESTRICT,
  name text NOT NULL,
  start_date date NOT NULL,
  end_date date NOT NULL,
  status text NOT NULL DEFAULT 'planned' CHECK (status IN ('planned','active','completed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (end_date >= start_date),
  UNIQUE (school_id, id),
  UNIQUE (school_id, name)
);

CREATE TABLE IF NOT EXISTS terms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  academic_year_id uuid NOT NULL,
  name text NOT NULL,
  start_date date NOT NULL,
  end_date date NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (end_date >= start_date),
  FOREIGN KEY (school_id, academic_year_id)
    REFERENCES academic_years(school_id, id) ON DELETE RESTRICT,
  UNIQUE (school_id, id),
  UNIQUE (school_id, academic_year_id, name)
);

CREATE TABLE IF NOT EXISTS school_classes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  academic_year_id uuid NOT NULL,
  name text NOT NULL,
  stream_name text NOT NULL DEFAULT '',
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, academic_year_id)
    REFERENCES academic_years(school_id, id) ON DELETE RESTRICT,
  UNIQUE (school_id, id),
  UNIQUE (school_id, academic_year_id, name, stream_name)
);

CREATE TABLE IF NOT EXISTS subjects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES schools(id) ON DELETE RESTRICT,
  name text NOT NULL,
  code text NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  UNIQUE (school_id, id),
  UNIQUE (school_id, code)
);

CREATE TABLE IF NOT EXISTS students (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES schools(id) ON DELETE RESTRICT,
  admission_number text NOT NULL,
  display_name text NOT NULL,
  class_id uuid,
  student_status text NOT NULL DEFAULT 'active'
    CHECK (student_status IN ('active','transferred','graduated','withdrawn')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, class_id)
    REFERENCES school_classes(school_id, id) ON DELETE RESTRICT,
  UNIQUE (school_id, id),
  UNIQUE (school_id, admission_number)
);

CREATE TABLE IF NOT EXISTS staff_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  user_id uuid NOT NULL,
  staff_number text NOT NULL,
  employment_status text NOT NULL DEFAULT 'active'
    CHECK (employment_status IN ('active','suspended','left')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, user_id)
    REFERENCES school_memberships(school_id, user_id) ON DELETE RESTRICT,
  UNIQUE (school_id, id),
  UNIQUE (school_id, staff_number)
);

CREATE TABLE IF NOT EXISTS teaching_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  staff_user_id uuid NOT NULL,
  staff_role text NOT NULL DEFAULT 'teacher' CHECK (staff_role = 'teacher'),
  class_id uuid NOT NULL,
  subject_id uuid NOT NULL,
  academic_year_id uuid NOT NULL,
  assignment_status text NOT NULL DEFAULT 'active'
    CHECK (assignment_status IN ('active','inactive')),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, staff_user_id, staff_role)
    REFERENCES school_memberships(school_id, user_id, role) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, class_id)
    REFERENCES school_classes(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, subject_id)
    REFERENCES subjects(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, academic_year_id)
    REFERENCES academic_years(school_id, id) ON DELETE RESTRICT,
  UNIQUE (school_id, id),
  UNIQUE (school_id, staff_user_id, class_id, subject_id, academic_year_id)
);

CREATE TABLE IF NOT EXISTS guardian_student_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  guardian_user_id uuid NOT NULL,
  guardian_role text NOT NULL DEFAULT 'guardian' CHECK (guardian_role = 'guardian'),
  student_id uuid NOT NULL,
  verification_status text NOT NULL DEFAULT 'pending'
    CHECK (verification_status IN ('pending','verified','rejected','revoked')),
  verified_by uuid,
  verifier_role text,
  verified_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, guardian_user_id, guardian_role)
    REFERENCES school_memberships(school_id, user_id, role) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, student_id)
    REFERENCES students(school_id, id) ON DELETE RESTRICT,
  CHECK (verifier_role IS NULL OR verifier_role IN ('school_admin','staff')),
  FOREIGN KEY (school_id, verified_by, verifier_role)
    REFERENCES school_memberships(school_id, user_id, role) ON DELETE RESTRICT,
  CHECK (
    (verification_status = 'verified' AND verified_by IS NOT NULL AND verifier_role IS NOT NULL AND verified_at IS NOT NULL)
    OR (verification_status <> 'verified' AND verified_by IS NULL AND verifier_role IS NULL AND verified_at IS NULL)
  ),
  UNIQUE (school_id, guardian_user_id, student_id)
);

CREATE TABLE IF NOT EXISTS audit_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES schools(id) ON DELETE RESTRICT,
  actor_user_id uuid REFERENCES user_accounts(id) ON DELETE RESTRICT,
  action text NOT NULL,
  entity_type text NOT NULL,
  entity_id uuid,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  server_created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_memberships_user_status
  ON school_memberships(user_id, status);
CREATE INDEX IF NOT EXISTS idx_students_school_class
  ON students(school_id, class_id) WHERE student_status = 'active';
CREATE INDEX IF NOT EXISTS idx_assignments_teacher
  ON teaching_assignments(school_id, staff_user_id, assignment_status);
CREATE INDEX IF NOT EXISTS idx_guardian_links_guardian
  ON guardian_student_links(school_id, guardian_user_id, verification_status);
CREATE INDEX IF NOT EXISTS idx_audit_school_time
  ON audit_events(school_id, server_created_at DESC);

COMMIT;
