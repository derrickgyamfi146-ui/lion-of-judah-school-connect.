-- Daily attendance records with class/tenant integrity and RLS.
BEGIN;

CREATE TABLE public.student_class_enrollments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  student_id uuid NOT NULL,
  class_id uuid NOT NULL,
  start_date date NOT NULL,
  end_date date,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (end_date IS NULL OR end_date >= start_date),
  FOREIGN KEY (school_id, student_id)
    REFERENCES public.students(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, class_id)
    REFERENCES public.school_classes(school_id, id) ON DELETE RESTRICT,
  UNIQUE (school_id, student_id, class_id, start_date)
);

CREATE INDEX idx_student_enrollments_by_date
  ON public.student_class_enrollments(school_id, student_id, start_date, end_date);

ALTER TABLE public.student_class_enrollments ENABLE ROW LEVEL SECURITY;

CREATE POLICY student_enrollments_read_scope
  ON public.student_class_enrollments
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR public.is_assigned_teacher(school_id, class_id)
    OR public.is_verified_guardian(school_id, student_id)
  );

CREATE POLICY student_enrollments_admin_insert
  ON public.student_class_enrollments
  FOR INSERT TO school_app_api
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY student_enrollments_admin_update
  ON public.student_class_enrollments
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

GRANT SELECT, INSERT, UPDATE ON public.student_class_enrollments TO school_app_api;
REVOKE DELETE ON public.student_class_enrollments FROM school_app_api;

CREATE TABLE public.attendance_records (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  student_id uuid NOT NULL,
  class_id uuid NOT NULL,
  attendance_date date NOT NULL,
  status text NOT NULL CHECK (status IN ('present','absent','late','excused')),
  reason text CHECK (reason IS NULL OR length(reason) <= 500),
  recorded_by uuid NOT NULL,
  recorded_by_role text NOT NULL CHECK (recorded_by_role IN ('school_admin','teacher')),
  operation_id uuid NOT NULL UNIQUE,
  device_recorded_at timestamptz NOT NULL,
  server_created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, student_id)
    REFERENCES public.students(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, class_id)
    REFERENCES public.school_classes(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, recorded_by, recorded_by_role)
    REFERENCES public.school_memberships(school_id, user_id, role) ON DELETE RESTRICT,
  UNIQUE (school_id, student_id, attendance_date)
);

CREATE INDEX idx_attendance_school_class_date
  ON public.attendance_records(school_id, class_id, attendance_date);
CREATE INDEX idx_attendance_school_student_date
  ON public.attendance_records(school_id, student_id, attendance_date DESC);

ALTER TABLE public.attendance_records ENABLE ROW LEVEL SECURITY;

CREATE POLICY attendance_read_scope
  ON public.attendance_records
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR public.is_assigned_teacher(school_id, class_id)
    OR public.is_verified_guardian(school_id, student_id)
  );

CREATE POLICY attendance_insert_scope
  ON public.attendance_records
  FOR INSERT TO school_app_api
  WITH CHECK (
    recorded_by = public.request_user_id()
    AND (
      (recorded_by_role = 'school_admin'
        AND public.has_school_role(school_id, ARRAY['school_admin']))
      OR
      (recorded_by_role = 'teacher'
        AND public.is_assigned_teacher(school_id, class_id))
    )
  );

GRANT SELECT, INSERT ON public.attendance_records TO school_app_api;
REVOKE UPDATE, DELETE ON public.attendance_records FROM school_app_api;

COMMIT;
