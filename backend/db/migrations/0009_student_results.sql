-- Published student results with school, class, teacher and guardian isolation.
BEGIN;

CREATE TABLE IF NOT EXISTS public.student_results (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  student_id uuid NOT NULL,
  class_id uuid NOT NULL,
  subject_id uuid NOT NULL,
  term_id uuid NOT NULL,
  assessment_name text NOT NULL CHECK (length(trim(assessment_name)) BETWEEN 1 AND 180),
  score numeric(7,2) NOT NULL CHECK (score >= 0),
  maximum_score numeric(7,2) NOT NULL CHECK (maximum_score > 0 AND score <= maximum_score),
  teacher_comment text NOT NULL DEFAULT '' CHECK (length(teacher_comment) <= 2000),
  result_status text NOT NULL DEFAULT 'draft' CHECK (result_status IN ('draft','published')),
  recorded_by uuid NOT NULL,
  published_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, student_id)
    REFERENCES public.students(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, class_id)
    REFERENCES public.school_classes(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, subject_id)
    REFERENCES public.subjects(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, term_id)
    REFERENCES public.terms(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, recorded_by)
    REFERENCES public.school_memberships(school_id, user_id) ON DELETE RESTRICT,
  CHECK (
    (result_status = 'published' AND published_at IS NOT NULL)
    OR (result_status = 'draft' AND published_at IS NULL)
  ),
  UNIQUE (school_id, id)
);

CREATE INDEX IF NOT EXISTS idx_student_results_guardian
  ON public.student_results(school_id, student_id, published_at DESC, id DESC)
  WHERE result_status = 'published';
CREATE INDEX IF NOT EXISTS idx_student_results_teacher
  ON public.student_results(school_id, class_id, subject_id, term_id);

ALTER TABLE public.student_results ENABLE ROW LEVEL SECURITY;

-- Guardians may read only the subject labels needed for their linked child's
-- published result rows; this avoids widening general subject-directory access.
CREATE POLICY subjects_read_published_guardian_results ON public.subjects
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['guardian'])
    AND EXISTS (
      SELECT 1
        FROM public.student_results r
       WHERE r.school_id = subjects.school_id
         AND r.subject_id = subjects.id
         AND r.result_status = 'published'
         AND public.is_verified_guardian(r.school_id, r.student_id)
    )
  );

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
  );

CREATE POLICY student_results_insert_scope ON public.student_results
  FOR INSERT TO school_app_api
  WITH CHECK (
    recorded_by = public.request_user_id()
    AND (
      public.has_school_role(school_id, ARRAY['school_admin'])
      OR (
        public.is_assigned_teacher(school_id, class_id)
        AND EXISTS (
          SELECT 1 FROM public.teaching_assignments ta
          WHERE ta.school_id = student_results.school_id
            AND ta.staff_user_id = public.request_user_id()
            AND ta.class_id = student_results.class_id
            AND ta.subject_id = student_results.subject_id
            AND ta.assignment_status = 'active'
        )
      )
    )
  );

CREATE POLICY student_results_update_scope ON public.student_results
  FOR UPDATE TO school_app_api
  USING (
    result_status = 'draft'
    AND (
      public.has_school_role(school_id, ARRAY['school_admin'])
      OR (
        public.is_assigned_teacher(school_id, class_id)
        AND EXISTS (
          SELECT 1 FROM public.teaching_assignments ta
          WHERE ta.school_id = student_results.school_id
            AND ta.staff_user_id = public.request_user_id()
            AND ta.class_id = student_results.class_id
            AND ta.subject_id = student_results.subject_id
            AND ta.assignment_status = 'active'
        )
      )
    )
  )
  WITH CHECK (
    recorded_by = public.request_user_id()
    AND (
      public.has_school_role(school_id, ARRAY['school_admin'])
    OR (
      public.is_assigned_teacher(school_id, class_id)
      AND EXISTS (
        SELECT 1 FROM public.teaching_assignments ta
        WHERE ta.school_id = student_results.school_id
          AND ta.staff_user_id = public.request_user_id()
          AND ta.class_id = student_results.class_id
          AND ta.subject_id = student_results.subject_id
          AND ta.assignment_status = 'active'
      )
    )
    )
  );

GRANT SELECT, INSERT, UPDATE ON public.student_results TO school_app_api;
REVOKE DELETE, TRUNCATE ON public.student_results FROM school_app_api;

COMMIT;
