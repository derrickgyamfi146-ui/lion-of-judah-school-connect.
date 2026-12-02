-- Parent-initiated child relationship requests. No student record is exposed
-- until an administrator approves an exact admission-number/name match.
BEGIN;
CREATE TABLE public.guardian_link_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE RESTRICT,
  guardian_user_id uuid NOT NULL,
  guardian_role text NOT NULL DEFAULT 'guardian' CHECK (guardian_role = 'guardian'),
  admission_number text NOT NULL CHECK (length(trim(admission_number)) BETWEEN 1 AND 64),
  learner_name text NOT NULL CHECK (length(trim(learner_name)) BETWEEN 1 AND 160),
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','verified','rejected','expired')),
  student_id uuid,
  reviewed_by uuid,
  reviewer_role text,
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '30 days'),
  FOREIGN KEY (school_id, guardian_user_id, guardian_role)
    REFERENCES public.school_memberships(school_id, user_id, role) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, student_id)
    REFERENCES public.students(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, reviewed_by, reviewer_role)
    REFERENCES public.school_memberships(school_id, user_id, role) ON DELETE RESTRICT,
  CHECK ((status = 'verified' AND student_id IS NOT NULL AND reviewed_by IS NOT NULL
          AND reviewer_role = 'school_admin' AND reviewed_at IS NOT NULL)
      OR (status <> 'verified' AND student_id IS NULL AND reviewed_by IS NULL
          AND reviewer_role IS NULL AND reviewed_at IS NULL)),
  UNIQUE (school_id, id)
);
CREATE UNIQUE INDEX guardian_link_requests_one_pending
  ON public.guardian_link_requests(school_id, guardian_user_id, admission_number)
  WHERE status = 'pending';
CREATE INDEX guardian_link_requests_admin_queue
  ON public.guardian_link_requests(school_id, created_at)
  WHERE status = 'pending';
ALTER TABLE public.guardian_link_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY guardian_link_requests_read_own_or_admin
  ON public.guardian_link_requests FOR SELECT TO school_app_api
  USING (guardian_user_id = public.request_user_id()
      OR public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY guardian_link_requests_insert_own
  ON public.guardian_link_requests FOR INSERT TO school_app_api
  WITH CHECK (
    guardian_user_id = public.request_user_id()
    AND public.has_school_role(school_id, ARRAY['guardian'])
  );
CREATE POLICY guardian_link_requests_admin_update
  ON public.guardian_link_requests FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
GRANT SELECT, INSERT, UPDATE ON public.guardian_link_requests TO school_app_api;
REVOKE DELETE ON public.guardian_link_requests FROM school_app_api;
COMMIT;
