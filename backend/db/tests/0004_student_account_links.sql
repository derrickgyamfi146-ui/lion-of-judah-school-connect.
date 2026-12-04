-- Student account link and own-record RLS tests. Synthetic fixtures only.
\set ON_ERROR_STOP on
BEGIN;

INSERT INTO public.schools(id,name) VALUES
 ('30000000-0000-4000-8000-000000000001','Student Link Test School');
INSERT INTO public.user_accounts(id,identity_subject,display_name) VALUES
 ('30000000-0000-4000-8000-000000000011','student-link-admin','Test Admin'),
 ('30000000-0000-4000-8000-000000000012','student-link-user-a','Student A'),
 ('30000000-0000-4000-8000-000000000013','student-link-user-b','Student B');
INSERT INTO public.school_memberships(school_id,user_id,role) VALUES
 ('30000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000011','school_admin'),
 ('30000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000012','student'),
 ('30000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000013','student');
INSERT INTO public.academic_years(id,school_id,name,start_date,end_date) VALUES
 ('30000000-0000-4000-8000-000000000021','30000000-0000-4000-8000-000000000001','Student Link Year','2026-09-01','2027-07-31');
INSERT INTO public.school_classes(id,school_id,academic_year_id,name) VALUES
 ('30000000-0000-4000-8000-000000000022','30000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000021','Student Link Class');
INSERT INTO public.students(id,school_id,admission_number,display_name,class_id) VALUES
 ('30000000-0000-4000-8000-000000000031','30000000-0000-4000-8000-000000000001','SL-A-001','Student A Record','30000000-0000-4000-8000-000000000022'),
 ('30000000-0000-4000-8000-000000000032','30000000-0000-4000-8000-000000000001','SL-B-002','Student B Record','30000000-0000-4000-8000-000000000022');

SET LOCAL ROLE school_app_api;
SELECT set_config('app.user_id','30000000-0000-4000-8000-000000000011',true);
INSERT INTO public.student_user_links(
 school_id,student_id,student_user_id,approved_by,approval_reference
) VALUES (
 '30000000-0000-4000-8000-000000000001',
 '30000000-0000-4000-8000-000000000031',
 '30000000-0000-4000-8000-000000000012',
 '30000000-0000-4000-8000-000000000011',
 'TEST-ADMIN-APPROVAL-001'
);

-- Switch to the linked student's identity before checking student-scoped access.
SELECT set_config('app.user_id','30000000-0000-4000-8000-000000000012',true);

DO $student_link_checks$
BEGIN
  IF NOT public.is_linked_student(
    '30000000-0000-4000-8000-000000000001',
    '30000000-0000-4000-8000-000000000031'
  ) THEN
    RAISE EXCEPTION 'Linked student must be recognized for their own record';
  END IF;
  IF public.is_linked_student(
    '30000000-0000-4000-8000-000000000001',
    '30000000-0000-4000-8000-000000000032'
  ) THEN
    RAISE EXCEPTION 'Student must not be recognized for another student record';
  END IF;
END $student_link_checks$;

SELECT set_config('app.user_id','30000000-0000-4000-8000-000000000012',true);
DO $student_scope$
BEGIN
  IF (SELECT count(*) FROM public.students) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.students
        WHERE id = '30000000-0000-4000-8000-000000000031'
     ) THEN
    RAISE EXCEPTION 'Student account must see only its own student record';
  END IF;
  IF (SELECT count(*) FROM public.student_user_links) <> 1 THEN
    RAISE EXCEPTION 'Student account must see only its own link';
  END IF;
END $student_scope$;

DO $student_cannot_link$
BEGIN
  BEGIN
    INSERT INTO public.student_user_links(
      school_id,student_id,student_user_id,approved_by,approval_reference
    ) VALUES (
      '30000000-0000-4000-8000-000000000001',
      '30000000-0000-4000-8000-000000000032',
      '30000000-0000-4000-8000-000000000013',
      '30000000-0000-4000-8000-000000000012',
      'STUDENT-MUST-NOT-APPROVE'
    );
    RAISE EXCEPTION 'A student must not be able to approve or create account links';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $student_cannot_link$;

ROLLBACK;
