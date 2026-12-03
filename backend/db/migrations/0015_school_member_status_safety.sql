-- Safe administrator-controlled school membership suspension/revocation.
-- The helper reveals only an active-admin count to active school administrators.
BEGIN;

CREATE OR REPLACE FUNCTION public.active_school_admin_count(p_school_id uuid)
RETURNS integer
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT count(*)::integer
    FROM public.school_memberships sm
    JOIN public.user_accounts ua ON ua.id = sm.user_id
    JOIN public.schools s ON s.id = sm.school_id
   WHERE sm.school_id = p_school_id
     AND sm.role = 'school_admin'
     AND sm.status = 'active'
     AND ua.account_active = true
     AND s.status = 'active'
     AND public.has_school_role(p_school_id, ARRAY['school_admin']);
$function$;

REVOKE ALL ON FUNCTION public.active_school_admin_count(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.active_school_admin_count(uuid) TO school_app_api;


CREATE OR REPLACE FUNCTION public.list_school_members(p_school_id uuid)
RETURNS TABLE (
  user_id uuid,
  display_name text,
  role text,
  membership_status text,
  account_active boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT sm.user_id, ua.display_name, sm.role::text, sm.status::text, ua.account_active
    FROM public.school_memberships sm
    JOIN public.user_accounts ua ON ua.id = sm.user_id
   WHERE sm.school_id = p_school_id
     AND public.has_school_role(p_school_id, ARRAY['school_admin']);
$function$;

REVOKE ALL ON FUNCTION public.list_school_members(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_school_members(uuid) TO school_app_api;

COMMIT;
