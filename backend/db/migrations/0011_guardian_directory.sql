-- Minimal guardian directory for school administrators.
-- Keep direct user_accounts RLS self-only; expose only the minimum directory fields.
BEGIN;
CREATE OR REPLACE FUNCTION public.list_school_guardians(p_school_id uuid)
RETURNS TABLE (user_id uuid, display_name text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  SELECT ua.id, ua.display_name
    FROM public.school_memberships sm
    JOIN public.user_accounts ua ON ua.id = sm.user_id
    JOIN public.schools s ON s.id = sm.school_id
   WHERE sm.school_id = p_school_id
     AND sm.role = 'guardian'
     AND sm.status = 'active'
     AND ua.account_active = true
     AND s.status = 'active'
     AND public.has_school_role(p_school_id, ARRAY['school_admin'])
   ORDER BY ua.display_name, ua.id;
$$;
REVOKE ALL ON FUNCTION public.list_school_guardians(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_school_guardians(uuid) TO school_app_api;
COMMIT;
