-- Parent-to-school contact requests. This is in-app only; it does not send paid SMS.
BEGIN;
CREATE TABLE public.guardian_contact_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE RESTRICT,
  guardian_user_id uuid NOT NULL,
  guardian_role text NOT NULL DEFAULT 'guardian' CHECK (guardian_role = 'guardian'),
  student_id uuid,
  subject text NOT NULL CHECK (length(trim(subject)) BETWEEN 1 AND 120),
  message text NOT NULL CHECK (length(trim(message)) BETWEEN 1 AND 4000),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','responded','closed')),
  staff_reply text,
  replied_by uuid,
  replied_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, guardian_user_id, guardian_role)
    REFERENCES public.school_memberships(school_id, user_id, role) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, student_id)
    REFERENCES public.students(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, replied_by)
    REFERENCES public.school_memberships(school_id, user_id) ON DELETE RESTRICT,
  CHECK ((status = 'open' AND staff_reply IS NULL AND replied_by IS NULL AND replied_at IS NULL)
      OR (status IN ('responded','closed') AND staff_reply IS NOT NULL AND replied_by IS NOT NULL AND replied_at IS NOT NULL)),
  UNIQUE (school_id, id)
);
CREATE INDEX guardian_contact_requests_inbox
  ON public.guardian_contact_requests(school_id, created_at DESC);
ALTER TABLE public.guardian_contact_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY guardian_contact_requests_read_own_or_admin
  ON public.guardian_contact_requests FOR SELECT TO school_app_api
  USING (guardian_user_id = public.request_user_id()
      OR public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY guardian_contact_requests_insert_own
  ON public.guardian_contact_requests FOR INSERT TO school_app_api
  WITH CHECK (guardian_user_id = public.request_user_id()
      AND public.has_school_role(school_id, ARRAY['guardian']));
CREATE POLICY guardian_contact_requests_admin_update
  ON public.guardian_contact_requests FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
GRANT SELECT, INSERT, UPDATE ON public.guardian_contact_requests TO school_app_api;
REVOKE DELETE ON public.guardian_contact_requests FROM school_app_api;
COMMIT;
