-- Secure one-to-one student login links and student-owned read access.
-- Links are created only by a trusted school operator after checking identity
-- against school records. Admission numbers are never treated as passwords.
BEGIN;

CREATE TABLE public.student_user_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  student_id uuid NOT NULL,
  student_user_id uuid NOT NULL,
  student_role text NOT NULL DEFAULT 'student' CHECK (student_role = 'student'),
  approved_by uuid NOT NULL,
  approved_by_role text NOT NULL DEFAULT 'school_admin'
    CHECK (approved_by_role = 'school_admin'),
  approval_reference text NOT NULL
    CHECK (length(trim(approval_reference)) BETWEEN 2 AND 160),
  linked_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, student_id)
    REFERENCES public.students(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, student_user_id, student_role)
    REFERENCES public.school_memberships(school_id, user_id, role) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, approved_by, approved_by_role)
    REFERENCES public.school_memberships(school_id, user_id, role) ON DELETE RESTRICT,
  UNIQUE (school_id, student_id),
  UNIQUE (school_id, student_user_id)
);

CREATE INDEX idx_student_user_links_user
  ON public.student_user_links(school_id, student_user_id);

ALTER TABLE public.student_user_links ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.is_linked_student(
  p_school_id uuid,
  p_student_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT public.has_school_role(p_school_id, ARRAY['student'])
    AND EXISTS (
      SELECT 1
        FROM public.student_user_links sul
        JOIN public.students st
          ON st.school_id = sul.school_id
         AND st.id = sul.student_id
       WHERE sul.school_id = p_school_id
         AND sul.student_id = p_student_id
         AND sul.student_user_id = public.request_user_id()
         AND st.student_status = 'active'
    );
$$;

REVOKE ALL ON FUNCTION public.is_linked_student(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_linked_student(uuid, uuid) TO school_app_api;

CREATE POLICY student_user_links_read_self_or_admin
  ON public.student_user_links
  FOR SELECT TO school_app_api
  USING (
    student_user_id = public.request_user_id()
    OR public.has_school_role(school_id, ARRAY['school_admin'])
  );

-- Only a school administrator can create a link through the runtime API.
-- The unique constraints prevent one account or student being linked twice.
CREATE POLICY student_user_links_admin_insert
  ON public.student_user_links
  FOR INSERT TO school_app_api
  WITH CHECK (
    public.has_school_role(school_id, ARRAY['school_admin'])
    AND approved_by = public.request_user_id()
  );

GRANT SELECT, INSERT ON public.student_user_links TO school_app_api;
REVOKE UPDATE, DELETE, TRUNCATE ON public.student_user_links FROM school_app_api;

DROP POLICY students_read_scope ON public.students;
CREATE POLICY students_read_scope ON public.students
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR public.is_assigned_teacher(school_id, class_id)
    OR public.is_verified_guardian(school_id, id)
    OR public.is_linked_student(school_id, id)
  );

DROP POLICY student_enrollments_read_scope ON public.student_class_enrollments;
CREATE POLICY student_enrollments_read_scope
  ON public.student_class_enrollments
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR public.is_assigned_teacher(school_id, class_id)
    OR public.is_verified_guardian(school_id, student_id)
    OR public.is_linked_student(school_id, student_id)
  );

DROP POLICY attendance_read_scope ON public.attendance_records;
CREATE POLICY attendance_read_scope
  ON public.attendance_records
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR public.is_assigned_teacher(school_id, class_id)
    OR public.is_verified_guardian(school_id, student_id)
    OR public.is_linked_student(school_id, student_id)
  );

DROP POLICY fee_invoices_read_scope ON public.fee_invoices;
CREATE POLICY fee_invoices_read_scope ON public.fee_invoices
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR public.is_verified_guardian(school_id, student_id)
    OR public.is_linked_student(school_id, student_id)
  );

DROP POLICY fee_payments_read_scope ON public.fee_payments;
CREATE POLICY fee_payments_read_scope ON public.fee_payments
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR public.is_verified_guardian(school_id, student_id)
    OR public.is_linked_student(school_id, student_id)
  );

DROP POLICY subjects_read_published_guardian_results ON public.subjects;
CREATE POLICY subjects_read_published_guardian_results ON public.subjects
  FOR SELECT TO school_app_api
  USING (
    (
      public.has_school_role(school_id, ARRAY['guardian'])
      AND EXISTS (
        SELECT 1 FROM public.student_results r
         WHERE r.school_id = subjects.school_id
           AND r.subject_id = subjects.id
           AND r.result_status = 'published'
           AND public.is_verified_guardian(r.school_id, r.student_id)
      )
    )
    OR
    (
      public.has_school_role(school_id, ARRAY['student'])
      AND EXISTS (
        SELECT 1 FROM public.student_results r
         WHERE r.school_id = subjects.school_id
           AND r.subject_id = subjects.id
           AND r.result_status = 'published'
           AND public.is_linked_student(r.school_id, r.student_id)
      )
    )
  );

DROP POLICY student_results_read_scope ON public.student_results;
CREATE POLICY student_results_read_scope ON public.student_results
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR (public.is_assigned_teacher(school_id, class_id)
        AND EXISTS (
          SELECT 1 FROM public.teaching_assignments ta
          WHERE ta.school_id = student_results.school_id
            AND ta.staff_user_id = public.request_user_id()
            AND ta.class_id = student_results.class_id
            AND ta.subject_id = student_results.subject_id
            AND ta.assignment_status = 'active'
        ))
    OR (result_status = 'published'
        AND public.is_verified_guardian(school_id, student_id))
    OR (result_status = 'published'
        AND public.is_linked_student(school_id, student_id))
  );

COMMIT;
