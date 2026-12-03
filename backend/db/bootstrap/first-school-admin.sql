\set ON_ERROR_STOP on

-- Run once, after all schema migrations. This script accepts a Firebase UID,
-- not an email/password or a client-supplied role. It must be run by the
-- trusted database owner/operator, never by the mobile API account.

BEGIN;

-- Serialize the one-time bootstrap check so two operators cannot race.
SELECT pg_advisory_xact_lock(hashtext('lion-school-connect/first-admin-bootstrap/v1'));

CREATE TEMP TABLE _first_admin_parameters (
  school_name text NOT NULL,
  admin_display_name text NOT NULL,
  firebase_uid text NOT NULL
) ON COMMIT DROP;

INSERT INTO _first_admin_parameters(school_name, admin_display_name, firebase_uid)
VALUES (:'school_name', :'admin_display_name', :'firebase_uid');

DO $bootstrap_guard$
DECLARE
  p record;
BEGIN
  SELECT * INTO STRICT p FROM pg_temp._first_admin_parameters;

  IF length(trim(p.school_name)) NOT BETWEEN 2 AND 180 THEN
    RAISE EXCEPTION 'School name must be 2–180 characters.';
  END IF;
  IF length(trim(p.admin_display_name)) NOT BETWEEN 1 AND 160 THEN
    RAISE EXCEPTION 'Administrator display name must be 1–160 characters.';
  END IF;
  IF length(trim(p.firebase_uid)) NOT BETWEEN 1 AND 255 THEN
    RAISE EXCEPTION 'Firebase UID must be 1–255 characters.';
  END IF;
  IF EXISTS (
    SELECT 1
      FROM public.school_memberships
     WHERE role = 'school_admin' AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'An active school administrator already exists. Use the approved member-provisioning process instead.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.user_accounts
     WHERE identity_subject = p.firebase_uid
  ) THEN
    RAISE EXCEPTION 'This Firebase UID is already mapped to an account. Refusing to reuse it for bootstrap.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.schools
     WHERE lower(trim(name)) = lower(trim(p.school_name))
  ) THEN
    RAISE EXCEPTION 'A school with this name already exists. Refusing to create a duplicate.';
  END IF;
END
$bootstrap_guard$;

WITH parameters AS (
  SELECT trim(school_name) AS school_name,
         trim(admin_display_name) AS display_name,
         trim(firebase_uid) AS firebase_uid
    FROM pg_temp._first_admin_parameters
),
created_school AS (
  INSERT INTO public.schools(name, locale)
  SELECT school_name, 'en-GH' FROM parameters
  RETURNING id
),
created_account AS (
  INSERT INTO public.user_accounts(identity_subject, display_name)
  SELECT firebase_uid, display_name FROM parameters
  RETURNING id
),
created_membership AS (
  INSERT INTO public.school_memberships(school_id, user_id, role, status)
  SELECT s.id, u.id, 'school_admin', 'active'
    FROM created_school s CROSS JOIN created_account u
  RETURNING id, school_id, user_id
),
created_audit AS (
  INSERT INTO public.audit_events(
    school_id, actor_user_id, action, entity_type, entity_id, details
  )
  SELECT school_id, user_id, 'first_school_admin_bootstrapped',
         'school_membership', id, jsonb_build_object('role', 'school_admin')
    FROM created_membership
  RETURNING id
)
SELECT m.school_id::text AS school_id,
       m.user_id::text AS first_admin_user_id,
       m.id::text AS membership_id
  FROM created_membership m
 CROSS JOIN created_audit;

COMMIT;
