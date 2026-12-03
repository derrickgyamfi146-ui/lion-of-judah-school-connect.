-- Structural/integrity smoke tests. Uses synthetic records only.
\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
  school_a uuid := gen_random_uuid();
  school_b uuid := gen_random_uuid();
  year_a uuid := gen_random_uuid();
  year_b uuid := gen_random_uuid();
  class_a uuid := gen_random_uuid();
  term_a uuid := gen_random_uuid();
  user_a uuid := gen_random_uuid();
  guardian_a uuid := gen_random_uuid();
  student_a uuid := gen_random_uuid();
BEGIN
  INSERT INTO schools(id,name) VALUES (school_a,'Test School A'),(school_b,'Test School B');
  INSERT INTO user_accounts(id,identity_subject,display_name)
    VALUES (user_a,'test-subject-a','Test Admin');
  INSERT INTO user_accounts(id,identity_subject,display_name)
    VALUES (guardian_a,'test-guardian-subject','Test Guardian');
  INSERT INTO school_memberships(school_id,user_id,role)
    VALUES (school_a,user_a,'school_admin'),(school_a,guardian_a,'guardian');
  INSERT INTO academic_years(id,school_id,name,start_date,end_date)
    VALUES (year_a,school_a,'2026/27','2026-09-01','2027-07-31'),
           (year_b,school_b,'2026/27','2026-09-01','2027-07-31');
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'academic_years'
       AND column_name = 'archived_at' AND data_type = 'timestamp with time zone'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'terms'
       AND column_name = 'archived_at' AND data_type = 'timestamp with time zone'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'terms'
       AND column_name = 'is_active' AND data_type = 'boolean'
       AND column_default = 'true' AND is_nullable = 'NO'
  ) THEN
    RAISE EXCEPTION 'Academic record archival migration 0014 was not fully applied';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'active_school_admin_count'
      AND p.prorettype = 'integer'::regtype
  ) THEN
    RAISE EXCEPTION 'Membership safety migration 0015 was not applied';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'list_school_staff'
      AND p.prosecdef = true
  ) THEN
    RAISE EXCEPTION 'Staff directory migration 0016 must create a security-definer function';
  END IF;

  INSERT INTO terms(id,school_id,academic_year_id,name,start_date,end_date)
    VALUES (term_a,school_a,year_a,'Term 1','2026-09-01','2026-12-31');
  IF (SELECT is_active FROM terms WHERE id = term_a) IS DISTINCT FROM true
     OR (SELECT archived_at FROM terms WHERE id = term_a) IS NOT NULL
     OR (SELECT archived_at FROM academic_years WHERE id = year_a) IS NOT NULL THEN
    RAISE EXCEPTION 'New academic records must start active and unarchived';
  END IF;

  INSERT INTO school_classes(id,school_id,academic_year_id,name)
    VALUES (class_a,school_a,year_a,'JHS 1');
  INSERT INTO students(id,school_id,admission_number,display_name,class_id)
    VALUES (student_a,school_a,'TEST-001','Synthetic Student',class_a);

  BEGIN
    INSERT INTO students(school_id,admission_number,display_name,class_id)
      VALUES (school_a,'TEST-002','Wrong-school class',gen_random_uuid());
    RAISE EXCEPTION 'Expected cross-school/missing class foreign key to reject';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO students(school_id,admission_number,display_name)
      VALUES (school_a,'TEST-001','Duplicate admission number');
    RAISE EXCEPTION 'Expected duplicate admission number to reject';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO terms(school_id,academic_year_id,name,start_date,end_date)
      VALUES (school_a,year_b,'Wrong school term','2026-09-01','2026-12-01');
    RAISE EXCEPTION 'Expected cross-school academic year to reject';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO guardian_student_links(school_id,guardian_user_id,guardian_role,student_id,
      verification_status,verified_by,verifier_role,verified_at)
      VALUES (school_a,guardian_a,'guardian',student_a,'verified',NULL,NULL,now());
    RAISE EXCEPTION 'Expected incomplete verification record to reject';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  IF (SELECT count(*) FROM students WHERE id = student_a AND school_id = school_a) <> 1 THEN
    RAISE EXCEPTION 'Synthetic fixture was not stored as expected';
  END IF;
END $$;
ROLLBACK;
