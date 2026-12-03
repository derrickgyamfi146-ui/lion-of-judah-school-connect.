\set ON_ERROR_STOP on

-- Run only by the trusted database owner/operator after the first admin has
-- signed in with the school-approved Firebase account. The approving Firebase
-- UID must already be an active school administrator in this school.

BEGIN;

-- Serialize account provisioning and its duplicate checks.
SELECT pg_advisory_xact_lock(hashtext('lion-school-connect/school-member-provision/v1'));

CREATE TEMP TABLE _member_parameters (
  school_id uuid NOT NULL,
  approving_admin_firebase_uid text NOT NULL,
  firebase_uid text NOT NULL,
  display_name text NOT NULL,
  role text NOT NULL,
  staff_number text
) ON COMMIT DROP;

INSERT INTO _member_parameters(
  school_id, approving_admin_firebase_uid, firebase_uid,
  display_name, role, staff_number
)
VALUES (
  :'school_id'::uuid,
  :'approving_admin_firebase_uid',
  :'firebase_uid',
  :'display_name',
  :'role',
  NULLIF(trim(:'staff_number'), '')
);

DO $provision_guard$
DECLARE
  p record;
BEGIN
  SELECT * INTO STRICT p FROM pg_temp._member_parameters;

  IF length(trim(p.approving_admin_firebase_uid)) NOT BETWEEN 1 AND 255 OR
     length(trim(p.firebase_uid)) NOT BETWEEN 1 AND 255 THEN
    RAISE EXCEPTION 'Firebase UIDs must be 1–255 characters.';
  END IF;
  IF length(trim(p.display_name)) NOT BETWEEN 1 AND 160 THEN
    RAISE EXCEPTION 'Display name must be 1–160 characters.';
  END IF;
  IF p.role NOT IN ('school_admin', 'teacher', 'staff', 'guardian') THEN
    RAISE EXCEPTION 'Role must be school_admin, teacher, staff, or guardian.';
  END IF;
  IF p.role IN ('teacher', 'staff') AND
     (p.staff_number IS NULL OR length(trim(p.staff_number)) NOT BETWEEN 1 AND 64) THEN
    RAISE EXCEPTION 'Teacher and staff accounts require a staff number.';
  END IF;
  IF p.role NOT IN ('teacher', 'staff') AND p.staff_number IS NOT NULL THEN
    RAISE EXCEPTION 'A staff number is only valid for teacher or staff accounts.';
  END IF;
  IF NOT EXISTS (
    SELECT 1
      FROM public.schools
     WHERE id = p.school_id AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'The selected active school does not exist.';
  END IF;
  IF NOT EXISTS (
    SELECT 1
      FROM public.user_accounts ua
      JOIN public.school_memberships sm
        ON sm.user_id = ua.id AND sm.school_id = p.school_id
     WHERE ua.identity_subject = p.approving_admin_firebase_uid
       AND ua.account_active = true
       AND sm.role = 'school_admin' AND sm.status = 'active'
  ) THEN
    RAISE EXCEPTION 'The approving Firebase UID is not an active school administrator for this school.';
  END IF;
  IF p.firebase_uid = p.approving_admin_firebase_uid THEN
    RAISE EXCEPTION 'An administrator cannot provision their own account again.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.user_accounts
     WHERE identity_subject = p.firebase_uid
  ) THEN
    RAISE EXCEPTION 'This Firebase UID is already mapped to an account.';
  END IF;
  IF p.staff_number IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.staff_profiles
     WHERE school_id = p.school_id AND staff_number = p.staff_number
  ) THEN
    RAISE EXCEPTION 'This staff number is already in use in the school.';
  END IF;
END
$provision_guard$;

WITH parameters AS (
  SELECT * FROM pg_temp._member_parameters
),
approver AS (
  SELECT ua.id AS user_id, p.school_id
    FROM parameters p
    JOIN public.user_accounts ua
      ON ua.identity_subject = p.approving_admin_firebase_uid
),
created_account AS (
  INSERT INTO public.user_accounts(identity_subject, display_name)
  SELECT trim(firebase_uid), trim(display_name) FROM parameters
  RETURNING id
),
created_membership AS (
  INSERT INTO public.school_memberships(school_id, user_id, role, status)
  SELECT p.school_id, u.id, p.role, 'active'
    FROM parameters p
    CROSS JOIN created_account u
  RETURNING id, school_id, user_id, role
),
created_staff_profile AS (
  INSERT INTO public.staff_profiles(school_id, user_id, staff_number)
  SELECT m.school_id, m.user_id, p.staff_number
    FROM created_membership m
    CROSS JOIN parameters p
   WHERE m.role IN ('teacher', 'staff')
  RETURNING id
),
created_audit AS (
  INSERT INTO public.audit_events(
    school_id, actor_user_id, action, entity_type, entity_id, details
  )
  SELECT m.school_id, a.user_id, 'school_member_provisioned',
         'school_membership', m.id,
         jsonb_build_object('role', m.role)
    FROM created_membership m
    JOIN approver a ON a.school_id = m.school_id
  RETURNING id
)
SELECT m.id::text AS membership_id,
       m.user_id::text AS provisioned_user_id,
       m.role,
       (SELECT count(*) FROM created_staff_profile) AS staff_profile_created
  FROM created_membership m
 CROSS JOIN created_audit;

COMMIT;
