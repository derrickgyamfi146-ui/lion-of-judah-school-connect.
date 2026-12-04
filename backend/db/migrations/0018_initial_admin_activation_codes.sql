-- First school administrator activation is completed only after a one-time
-- high-entropy code is redeemed by the matching authenticated Firebase identity.
BEGIN;

ALTER TABLE public.school_memberships
  DROP CONSTRAINT IF EXISTS school_memberships_status_check;

ALTER TABLE public.school_memberships
  ADD CONSTRAINT school_memberships_status_check
  CHECK (status IN ('pending', 'active', 'suspended', 'revoked'));

CREATE TABLE public.admin_activation_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  user_id uuid NOT NULL,
  membership_id uuid NOT NULL,
  code_sha256 text NOT NULL UNIQUE
    CHECK (code_sha256 ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz NOT NULL,
  redeemed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, user_id)
    REFERENCES public.school_memberships(school_id, user_id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, membership_id)
    REFERENCES public.school_memberships(school_id, id) ON DELETE RESTRICT,
  CHECK (expires_at > created_at),
  CHECK (redeemed_at IS NULL OR redeemed_at >= created_at)
);

CREATE INDEX admin_activation_codes_pending_lookup
  ON public.admin_activation_codes(user_id, expires_at)
  WHERE redeemed_at IS NULL;

ALTER TABLE public.admin_activation_codes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.admin_activation_codes FROM PUBLIC, school_app_api;

CREATE OR REPLACE FUNCTION public.redeem_initial_school_admin_activation(
  p_user_id uuid,
  p_code_sha256 text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  activation record;
BEGIN
  IF p_code_sha256 IS NULL OR p_code_sha256 !~ '^[0-9a-f]{64}$' THEN
    RETURN false;
  END IF;

  SELECT ac.id, ac.school_id, ac.membership_id
    INTO activation
    FROM public.admin_activation_codes ac
    JOIN public.school_memberships sm
      ON sm.school_id = ac.school_id
     AND sm.id = ac.membership_id
     AND sm.user_id = ac.user_id
    JOIN public.schools s ON s.id = ac.school_id
    JOIN public.user_accounts ua ON ua.id = ac.user_id
   WHERE ac.user_id = p_user_id
     AND ac.code_sha256 = p_code_sha256
     AND ac.redeemed_at IS NULL
     AND ac.expires_at > now()
     AND sm.role = 'school_admin'
     AND sm.status = 'pending'
     AND s.status = 'active'
     AND ua.account_active = true
   FOR UPDATE OF ac, sm;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  UPDATE public.school_memberships
     SET status = 'active'
   WHERE school_id = activation.school_id
     AND id = activation.membership_id
     AND user_id = p_user_id
     AND role = 'school_admin'
     AND status = 'pending';

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  UPDATE public.admin_activation_codes
     SET redeemed_at = now()
   WHERE id = activation.id
     AND redeemed_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Administrator activation code was already redeemed';
  END IF;

  INSERT INTO public.audit_events
    (school_id, actor_user_id, action, entity_type, entity_id, details)
  VALUES (
    activation.school_id,
    p_user_id,
    'initial_school_admin_activation_redeemed',
    'school_membership',
    activation.membership_id,
    jsonb_build_object('activation_method', 'single_use_code')
  );

  RETURN true;
END;
$function$;

REVOKE ALL ON FUNCTION public.redeem_initial_school_admin_activation(uuid, text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.redeem_initial_school_admin_activation(uuid, text)
  TO school_app_api;

COMMIT;
