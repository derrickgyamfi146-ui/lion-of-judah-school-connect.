-- School-issued, single-use invitations let an administrator add staff and
-- guardians without sharing database credentials or granting roles in the app.
-- Firebase identities are created by each invitee; the backend binds the verified
-- Firebase token subject to the role encoded in this invitation.
BEGIN;

CREATE TABLE public.school_member_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE RESTRICT,
  display_name text NOT NULL CHECK (length(trim(display_name)) BETWEEN 1 AND 160),
  role text NOT NULL CHECK (role IN ('teacher', 'guardian', 'staff')),
  staff_number text,
  created_by uuid NOT NULL REFERENCES public.user_accounts(id) ON DELETE RESTRICT,
  code_sha256 text NOT NULL UNIQUE CHECK (code_sha256 ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz NOT NULL,
  accepted_user_id uuid REFERENCES public.user_accounts(id) ON DELETE RESTRICT,
  accepted_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (role IN ('teacher', 'staff') AND staff_number IS NOT NULL
      AND length(trim(staff_number)) BETWEEN 1 AND 40)
    OR (role = 'guardian' AND staff_number IS NULL)
  ),
  CHECK (expires_at > created_at),
  CHECK (accepted_at IS NULL OR accepted_at >= created_at),
  CHECK (revoked_at IS NULL OR revoked_at >= created_at),
  CHECK (NOT (accepted_at IS NOT NULL AND revoked_at IS NOT NULL))
);

CREATE INDEX school_member_invitations_pending
  ON public.school_member_invitations(school_id, created_at DESC)
  WHERE accepted_at IS NULL AND revoked_at IS NULL;

ALTER TABLE public.school_member_invitations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.school_member_invitations FROM PUBLIC, school_app_api;

CREATE OR REPLACE FUNCTION public.issue_school_member_invitation(
  p_school_id uuid,
  p_actor_user_id uuid,
  p_display_name text,
  p_role text,
  p_staff_number text,
  p_code_sha256 text
)
RETURNS TABLE(invitation_id uuid, expires_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  new_id uuid;
  expiry timestamptz := now() + interval '7 days';
BEGIN
  IF p_actor_user_id IS DISTINCT FROM nullif(current_setting('app.user_id', true), '')::uuid
     OR NOT EXISTS (
       SELECT 1
         FROM public.school_memberships sm
         JOIN public.user_accounts ua ON ua.id = sm.user_id
         JOIN public.schools school ON school.id = sm.school_id
        WHERE sm.school_id = p_school_id
          AND sm.user_id = p_actor_user_id
          AND sm.role = 'school_admin'
          AND sm.status = 'active'
          AND ua.account_active = true
          AND school.status = 'active'
     ) THEN
    RAISE EXCEPTION 'School administrator permission required'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_display_name IS NULL OR length(trim(p_display_name)) NOT BETWEEN 1 AND 160
     OR p_role NOT IN ('teacher', 'guardian', 'staff')
     OR p_code_sha256 IS NULL OR p_code_sha256 !~ '^[0-9a-f]{64}$'
     OR (p_role IN ('teacher', 'staff') AND
         (p_staff_number IS NULL OR length(trim(p_staff_number)) NOT BETWEEN 1 AND 40))
     OR (p_role = 'guardian' AND p_staff_number IS NOT NULL) THEN
    RAISE EXCEPTION 'Invalid school member invitation details'
      USING ERRCODE = 'check_violation';
  END IF;

  IF p_role IN ('teacher', 'staff') AND EXISTS (
    SELECT 1
      FROM public.staff_profiles sp
     WHERE sp.school_id = p_school_id
       AND sp.staff_number = trim(p_staff_number)
  ) THEN
    RAISE EXCEPTION 'Staff number already exists in this school'
      USING ERRCODE = 'unique_violation';
  END IF;

  INSERT INTO public.school_member_invitations
    (school_id, display_name, role, staff_number, created_by, code_sha256, expires_at)
  VALUES
    (p_school_id, trim(p_display_name), p_role, NULLIF(trim(p_staff_number), ''),
     p_actor_user_id, p_code_sha256, expiry)
  RETURNING id INTO new_id;

  INSERT INTO public.audit_events
    (school_id, actor_user_id, action, entity_type, entity_id, details)
  VALUES
    (p_school_id, p_actor_user_id, 'school_member_invitation_created',
     'school_member_invitation', new_id,
     jsonb_build_object('role', p_role, 'expires_at', expiry));

  RETURN QUERY SELECT new_id, expiry;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_school_member_invitations(p_school_id uuid)
RETURNS TABLE(
  invitation_id uuid,
  display_name text,
  role text,
  staff_number text,
  expires_at timestamptz,
  accepted_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF NOT EXISTS (
       SELECT 1
         FROM public.school_memberships sm
         JOIN public.user_accounts ua ON ua.id = sm.user_id
         JOIN public.schools school ON school.id = sm.school_id
        WHERE sm.school_id = p_school_id
          AND sm.user_id = nullif(current_setting('app.user_id', true), '')::uuid
          AND sm.role = 'school_admin'
          AND sm.status = 'active'
          AND ua.account_active = true
          AND school.status = 'active'
     ) THEN
    RAISE EXCEPTION 'School administrator permission required'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  RETURN QUERY
    SELECT i.id, i.display_name, i.role, i.staff_number, i.expires_at,
           i.accepted_at, i.revoked_at, i.created_at
      FROM public.school_member_invitations i
     WHERE i.school_id = p_school_id
     ORDER BY i.created_at DESC, i.id DESC
     LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION public.revoke_school_member_invitation(
  p_school_id uuid,
  p_invitation_id uuid,
  p_actor_user_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  invitation_role text;
BEGIN
  IF p_actor_user_id IS DISTINCT FROM nullif(current_setting('app.user_id', true), '')::uuid
     OR NOT EXISTS (
       SELECT 1
         FROM public.school_memberships sm
         JOIN public.user_accounts ua ON ua.id = sm.user_id
         JOIN public.schools school ON school.id = sm.school_id
        WHERE sm.school_id = p_school_id
          AND sm.user_id = p_actor_user_id
          AND sm.role = 'school_admin'
          AND sm.status = 'active'
          AND ua.account_active = true
          AND school.status = 'active'
     ) THEN
    RAISE EXCEPTION 'School administrator permission required'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE public.school_member_invitations
     SET revoked_at = now()
   WHERE school_id = p_school_id
     AND id = p_invitation_id
     AND accepted_at IS NULL
     AND revoked_at IS NULL
     AND expires_at > now()
  RETURNING role INTO invitation_role;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  INSERT INTO public.audit_events
    (school_id, actor_user_id, action, entity_type, entity_id, details)
  VALUES
    (p_school_id, p_actor_user_id, 'school_member_invitation_revoked',
     'school_member_invitation', p_invitation_id,
     jsonb_build_object('role', invitation_role));

  RETURN true;
END;
$function$;

-- This function is the only route by which a previously unknown Firebase UID
-- can become a school member. The API passes the UID only after verifying its
-- signed Firebase ID token; the one-time code is a high-entropy bearer secret.
CREATE OR REPLACE FUNCTION public.redeem_school_member_invitation(
  p_identity_subject text,
  p_code_sha256 text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  invitation public.school_member_invitations%ROWTYPE;
  target_user_id uuid;
  existing_account_active boolean;
BEGIN
  IF p_identity_subject IS NULL OR length(trim(p_identity_subject)) NOT BETWEEN 1 AND 255
     OR p_code_sha256 IS NULL OR p_code_sha256 !~ '^[0-9a-f]{64}$' THEN
    RETURN false;
  END IF;

  SELECT * INTO invitation
    FROM public.school_member_invitations i
   JOIN public.schools school ON school.id = i.school_id
   WHERE i.code_sha256 = p_code_sha256
     AND i.accepted_at IS NULL
     AND i.revoked_at IS NULL
     AND i.expires_at > now()
     AND school.status = 'active'
   FOR UPDATE OF i;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  SELECT ua.id, ua.account_active
    INTO target_user_id, existing_account_active
    FROM public.user_accounts ua
   WHERE ua.identity_subject = p_identity_subject
   FOR UPDATE;

  IF FOUND THEN
    IF existing_account_active IS DISTINCT FROM true THEN
      RETURN false;
    END IF;
    IF EXISTS (
      SELECT 1 FROM public.school_memberships sm
       WHERE sm.school_id = invitation.school_id
         AND sm.user_id = target_user_id
    ) THEN
      RETURN false;
    END IF;
  ELSE
    INSERT INTO public.user_accounts(identity_subject, display_name, account_active)
    VALUES (p_identity_subject, invitation.display_name, true)
    RETURNING id INTO target_user_id;
  END IF;

  INSERT INTO public.school_memberships(school_id, user_id, role, status)
  VALUES (invitation.school_id, target_user_id, invitation.role, 'active');

  IF invitation.role IN ('teacher', 'staff') THEN
    INSERT INTO public.staff_profiles(school_id, user_id, staff_number, employment_status)
    VALUES (invitation.school_id, target_user_id, invitation.staff_number, 'active');
  END IF;

  UPDATE public.school_member_invitations
     SET accepted_user_id = target_user_id, accepted_at = now()
   WHERE id = invitation.id AND accepted_at IS NULL AND revoked_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invitation was already redeemed';
  END IF;

  INSERT INTO public.audit_events
    (school_id, actor_user_id, action, entity_type, entity_id, details)
  VALUES
    (invitation.school_id, target_user_id, 'school_member_invitation_accepted',
     'school_membership',
     (SELECT sm.id FROM public.school_memberships sm
       WHERE sm.school_id = invitation.school_id AND sm.user_id = target_user_id),
     jsonb_build_object('invitation_id', invitation.id,
                        'invited_by', invitation.created_by,
                        'role', invitation.role));

  RETURN true;
END;
$function$;

REVOKE ALL ON FUNCTION public.issue_school_member_invitation(uuid, uuid, text, text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.list_school_member_invitations(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.revoke_school_member_invitation(uuid, uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.redeem_school_member_invitation(text, text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.issue_school_member_invitation(uuid, uuid, text, text, text, text) TO school_app_api;
GRANT EXECUTE ON FUNCTION public.list_school_member_invitations(uuid) TO school_app_api;
GRANT EXECUTE ON FUNCTION public.revoke_school_member_invitation(uuid, uuid, uuid) TO school_app_api;
GRANT EXECUTE ON FUNCTION public.redeem_school_member_invitation(text, text) TO school_app_api;

COMMIT;
