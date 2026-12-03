-- Narrow administrator-only read access for the staff directory.
-- Avoid broadening user_accounts RLS: the API role may call this function only
-- after the verified request identity is bound to an active school admin.
BEGIN;

CREATE OR REPLACE FUNCTION public.list_school_staff(p_school_id uuid)
RETURNS TABLE (
  user_id uuid,
  display_name text,
  role text,
  staff_number text,
  employment_status text,
  membership_status text,
  account_active boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT sm.user_id,
         ua.display_name,
         sm.role::text,
         sp.staff_number,
         sp.employment_status,
         sm.status::text,
         ua.account_active
    FROM public.school_memberships sm
    JOIN public.user_accounts ua
      ON ua.id = sm.user_id
    JOIN public.staff_profiles sp
      ON sp.school_id = sm.school_id
     AND sp.user_id = sm.user_id
   WHERE sm.school_id = p_school_id
     AND sm.role IN ('teacher', 'staff')
     AND public.has_school_role(p_school_id, ARRAY['school_admin'])
   ORDER BY ua.display_name, sm.user_id;
$$;

REVOKE ALL ON FUNCTION public.list_school_staff(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_school_staff(uuid) TO school_app_api;

COMMIT;
