-- Row-level security baseline for trusted-API access.
-- The mobile app must never connect to PostgreSQL. The API authenticates users,
-- then sets app.user_id from the verified session inside each transaction.
-- The API login role must be a member of school_app_api and must not own tables.
BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'school_app_api') THEN
    CREATE ROLE school_app_api NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS;
  END IF;
END
$$;

CREATE OR REPLACE FUNCTION public.request_user_id()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SET search_path = pg_catalog
AS $$
DECLARE raw_id text;
BEGIN
  raw_id := nullif(current_setting('app.user_id', true), '');
  IF raw_id IS NULL THEN
    RETURN NULL;
  END IF;
  RETURN raw_id::uuid;
EXCEPTION WHEN invalid_text_representation THEN
  RETURN NULL;
END;
$$;

-- SECURITY DEFINER helpers are owned by the migration/table owner so their
-- membership lookups do not recursively invoke membership-table RLS.
-- Fixed search_path and schema-qualified objects prevent object shadowing.
CREATE OR REPLACE FUNCTION public.has_school_role(p_school_id uuid, p_roles text[])
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.school_memberships sm
    JOIN public.user_accounts ua ON ua.id = sm.user_id
    JOIN public.schools s ON s.id = sm.school_id
    WHERE sm.school_id = p_school_id
      AND sm.user_id = public.request_user_id()
      AND sm.status = 'active'
      AND ua.account_active = true
      AND s.status = 'active'
      AND sm.role = ANY (p_roles)
  );
$$;

CREATE OR REPLACE FUNCTION public.is_assigned_teacher(p_school_id uuid, p_class_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT public.has_school_role(p_school_id, ARRAY['teacher'])
    AND EXISTS (
      SELECT 1 FROM public.teaching_assignments ta
      WHERE ta.school_id = p_school_id
        AND ta.staff_user_id = public.request_user_id()
        AND ta.class_id = p_class_id
        AND ta.assignment_status = 'active'
    );
$$;

CREATE OR REPLACE FUNCTION public.is_verified_guardian(p_school_id uuid, p_student_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT public.has_school_role(p_school_id, ARRAY['guardian'])
    AND EXISTS (
      SELECT 1 FROM public.guardian_student_links gl
      WHERE gl.school_id = p_school_id
        AND gl.guardian_user_id = public.request_user_id()
        AND gl.student_id = p_student_id
        AND gl.verification_status = 'verified'
    );
$$;


-- Resolve an external identity subject only after the API has validated its JWT.
-- The mobile client never supplies this subject as proof of identity.
CREATE OR REPLACE FUNCTION public.resolve_identity_subject(p_subject text)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $resolve$
  SELECT ua.id
  FROM public.user_accounts ua
  WHERE ua.identity_subject = p_subject
    AND ua.account_active = true
  LIMIT 1;
$resolve$;
REVOKE ALL ON FUNCTION public.resolve_identity_subject(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_identity_subject(text) TO school_app_api;

REVOKE ALL ON FUNCTION public.request_user_id() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.has_school_role(uuid, text[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_assigned_teacher(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_verified_guardian(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_user_id() TO school_app_api;
GRANT EXECUTE ON FUNCTION public.has_school_role(uuid, text[]) TO school_app_api;
GRANT EXECUTE ON FUNCTION public.is_assigned_teacher(uuid, uuid) TO school_app_api;
GRANT EXECUTE ON FUNCTION public.is_verified_guardian(uuid, uuid) TO school_app_api;

ALTER TABLE public.schools ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.school_memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.academic_years ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.terms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.school_classes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subjects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.students ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teaching_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.guardian_student_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_events ENABLE ROW LEVEL SECURITY;

CREATE POLICY accounts_read_self ON public.user_accounts
  FOR SELECT TO school_app_api
  USING (id = public.request_user_id());
CREATE POLICY schools_read_member ON public.schools
  FOR SELECT TO school_app_api
  USING (public.has_school_role(id, ARRAY['school_admin','teacher','guardian','student','staff']));

CREATE POLICY memberships_read_self_or_admin ON public.school_memberships
  FOR SELECT TO school_app_api
  USING (user_id = public.request_user_id()
    OR public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY memberships_admin_insert ON public.school_memberships
  FOR INSERT TO school_app_api
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY memberships_admin_update ON public.school_memberships
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY years_read_member ON public.academic_years
  FOR SELECT TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin','teacher','guardian','student','staff']));
CREATE POLICY years_admin_insert ON public.academic_years
  FOR INSERT TO school_app_api
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY years_admin_update ON public.academic_years
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY terms_read_member ON public.terms
  FOR SELECT TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin','teacher','guardian','student','staff']));
CREATE POLICY terms_admin_insert ON public.terms
  FOR INSERT TO school_app_api
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY terms_admin_update ON public.terms
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY classes_read_scope ON public.school_classes
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin','staff'])
    OR public.is_assigned_teacher(school_id, id)
    OR EXISTS (
      SELECT 1 FROM public.students st
      WHERE st.school_id = school_classes.school_id
        AND st.class_id = school_classes.id
        AND public.is_verified_guardian(st.school_id, st.id)
    )
  );
CREATE POLICY classes_admin_insert ON public.school_classes
  FOR INSERT TO school_app_api
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY classes_admin_update ON public.school_classes
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY subjects_read_scope ON public.subjects
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin','staff'])
    OR EXISTS (
      SELECT 1 FROM public.teaching_assignments ta
      WHERE ta.school_id = subjects.school_id
        AND ta.subject_id = subjects.id
        AND ta.staff_user_id = public.request_user_id()
        AND ta.assignment_status = 'active'
    )
  );
CREATE POLICY subjects_admin_insert ON public.subjects
  FOR INSERT TO school_app_api
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY subjects_admin_update ON public.subjects
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY students_read_scope ON public.students
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin','staff'])
    OR public.is_assigned_teacher(school_id, class_id)
    OR public.is_verified_guardian(school_id, id)
  );
CREATE POLICY students_admin_insert ON public.students
  FOR INSERT TO school_app_api
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY students_admin_update ON public.students
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY staff_read_self_or_admin ON public.staff_profiles
  FOR SELECT TO school_app_api
  USING (user_id = public.request_user_id()
    OR public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY staff_admin_insert ON public.staff_profiles
  FOR INSERT TO school_app_api
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY staff_admin_update ON public.staff_profiles
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY assignments_read_self_or_admin ON public.teaching_assignments
  FOR SELECT TO school_app_api
  USING (staff_user_id = public.request_user_id()
    OR public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY assignments_admin_insert ON public.teaching_assignments
  FOR INSERT TO school_app_api
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY assignments_admin_update ON public.teaching_assignments
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY guardian_links_read_related ON public.guardian_student_links
  FOR SELECT TO school_app_api
  USING (guardian_user_id = public.request_user_id()
    OR public.has_school_role(school_id, ARRAY['school_admin','staff']));
CREATE POLICY guardian_links_admin_insert ON public.guardian_student_links
  FOR INSERT TO school_app_api
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY guardian_links_admin_update ON public.guardian_student_links
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY audit_read_admin ON public.audit_events
  FOR SELECT TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']));
CREATE POLICY audit_insert_api ON public.audit_events
  FOR INSERT TO school_app_api
  WITH CHECK (
    actor_user_id = public.request_user_id()
    AND public.has_school_role(school_id, ARRAY['school_admin','teacher','staff'])
  );

GRANT SELECT, INSERT, UPDATE ON
  public.school_memberships, public.academic_years, public.terms,
  public.school_classes, public.subjects, public.students, public.staff_profiles,
  public.teaching_assignments, public.guardian_student_links
TO school_app_api;
GRANT SELECT ON public.schools, public.user_accounts TO school_app_api;
GRANT INSERT ON public.audit_events TO school_app_api;
REVOKE UPDATE, INSERT, DELETE ON public.user_accounts, public.schools FROM school_app_api;
REVOKE DELETE ON
  public.school_memberships, public.academic_years, public.terms,
  public.school_classes, public.subjects, public.students, public.staff_profiles,
  public.teaching_assignments, public.guardian_student_links, public.audit_events
FROM school_app_api;

COMMIT;
