-- RLS integration tests. Synthetic fixtures only; run after migrations 0001 through 0017.
\set ON_ERROR_STOP on
BEGIN;

INSERT INTO schools(id,name) VALUES
 ('10000000-0000-4000-8000-000000000001','RLS Test School A'),
 ('20000000-0000-4000-8000-000000000002','RLS Test School B');
INSERT INTO user_accounts(id,identity_subject,display_name) VALUES
 ('10000000-0000-4000-8000-000000000011','rls-admin-a','RLS Admin A'),
 ('10000000-0000-4000-8000-000000000012','rls-guardian-a','RLS Guardian A'),
 ('10000000-0000-4000-8000-000000000013','rls-teacher-a','RLS Teacher A'),
 ('20000000-0000-4000-8000-000000000021','rls-admin-b','RLS Admin B'),
 ('10000000-0000-4000-8000-000000000014','rls-disabled-admin','Disabled Admin');
UPDATE user_accounts SET account_active = false WHERE id = '10000000-0000-4000-8000-000000000014';
INSERT INTO school_memberships(school_id,user_id,role) VALUES
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000011','school_admin'),
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000012','guardian'),
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000013','teacher'),
 ('20000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000021','school_admin'),
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000014','school_admin');
INSERT INTO staff_profiles (school_id, user_id, staff_number, employment_status)
VALUES ('10000000-0000-4000-8000-000000000001',
        '10000000-0000-4000-8000-000000000013', 'RLS-T-001', 'active');
INSERT INTO academic_years(id,school_id,name,start_date,end_date) VALUES
 ('10000000-0000-4000-8000-000000000031','10000000-0000-4000-8000-000000000001','RLS Year A','2026-09-01','2027-07-31'),
 ('20000000-0000-4000-8000-000000000032','20000000-0000-4000-8000-000000000002','RLS Year B','2026-09-01','2027-07-31');
INSERT INTO terms(id,school_id,academic_year_id,name,start_date,end_date) VALUES
 ('10000000-0000-4000-8000-000000000033','10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000031','RLS Term A','2026-09-01','2026-12-31');
INSERT INTO school_classes(id,school_id,academic_year_id,name) VALUES
 ('10000000-0000-4000-8000-000000000041','10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000031','RLS Class A'),
 ('20000000-0000-4000-8000-000000000042','20000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000032','RLS Class B'),
 ('10000000-0000-4000-8000-000000000043','10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000031','RLS Class A2'),
 ('10000000-0000-4000-8000-000000000044','10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000031','RLS Class A3');
INSERT INTO students(id,school_id,admission_number,display_name,class_id) VALUES
 ('10000000-0000-4000-8000-000000000051','10000000-0000-4000-8000-000000000001','RLS-A-1','RLS Student A','10000000-0000-4000-8000-000000000041'),
 ('10000000-0000-4000-8000-000000000053','10000000-0000-4000-8000-000000000001','RLS-A-2','RLS Student A2','10000000-0000-4000-8000-000000000043'),
 ('20000000-0000-4000-8000-000000000052','20000000-0000-4000-8000-000000000002','RLS-B-1','RLS Student B','20000000-0000-4000-8000-000000000042');
INSERT INTO subjects(id,school_id,name,code) VALUES
 ('10000000-0000-4000-8000-000000000081','10000000-0000-4000-8000-000000000001','Mathematics','MATH');
INSERT INTO teaching_assignments(
 school_id,staff_user_id,class_id,subject_id,academic_year_id
) VALUES (
 '10000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000013',
 '10000000-0000-4000-8000-000000000043',
 '10000000-0000-4000-8000-000000000081',
 '10000000-0000-4000-8000-000000000031'
);
INSERT INTO student_class_enrollments(school_id,student_id,class_id,start_date) VALUES
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000051','10000000-0000-4000-8000-000000000041','2026-09-01'),
 ('20000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000052','20000000-0000-4000-8000-000000000042','2026-09-01');
INSERT INTO guardian_student_links(
 school_id,guardian_user_id,student_id,verification_status,verified_by,verifier_role,verified_at
) VALUES (
 '10000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000012',
 '10000000-0000-4000-8000-000000000051',
 'verified',
 '10000000-0000-4000-8000-000000000011',
 'school_admin',
 now()
);

INSERT INTO sync_operation_receipts(
 operation_id,school_id,actor_user_id,operation_type,payload_sha256,outcome_status,outcome_json
) VALUES (
 '10000000-0000-4000-8000-000000000061',
 '10000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000011',
 'attendance.create',
 repeat('a',64),
 'accepted',
 '{"status":"accepted"}'::jsonb
);

DO $duplicate$
BEGIN
  BEGIN
    INSERT INTO sync_operation_receipts(
      operation_id,school_id,actor_user_id,operation_type,payload_sha256,outcome_status,outcome_json
    ) VALUES (
      '10000000-0000-4000-8000-000000000061',
      '10000000-0000-4000-8000-000000000001',
      '10000000-0000-4000-8000-000000000011',
      'attendance.create',repeat('a',64),'accepted','{"status":"accepted"}'::jsonb
    );
    RAISE EXCEPTION 'Expected duplicate operation ID to be rejected';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
END $duplicate$;

SET LOCAL ROLE school_app_api;
DO $identity_lookup$
BEGIN
  IF public.resolve_identity_subject('rls-admin-a') <> '10000000-0000-4000-8000-000000000011'::uuid THEN
    RAISE EXCEPTION 'Verified identity subject did not resolve to its internal account';
  END IF;
  IF public.resolve_identity_subject('unknown-subject') IS NOT NULL THEN
    RAISE EXCEPTION 'Unknown identity subject must not resolve to an account';
  END IF;
  IF public.resolve_identity_subject('rls-disabled-admin') IS NOT NULL THEN
    RAISE EXCEPTION 'A disabled account must not resolve to an API session';
  END IF;

  -- Even if an internal user ID is accidentally present in the transaction
  -- context, the role helper must still reject a globally disabled account.
  PERFORM set_config(
    'app.user_id',
    '10000000-0000-4000-8000-000000000014',
    true
  );
  IF public.has_school_role(
    '10000000-0000-4000-8000-000000000001',
    ARRAY['school_admin']
  ) THEN
    RAISE EXCEPTION 'A disabled account must not retain school-admin authority';
  END IF;

  -- Restore the active administrator for the remainder of this test session.
  PERFORM set_config(
    'app.user_id',
    '10000000-0000-4000-8000-000000000011',
    true
  );
END $identity_lookup$;
SELECT set_config('app.user_id','10000000-0000-4000-8000-000000000011',true);
DO $admin_count$
BEGIN
  IF public.active_school_admin_count('10000000-0000-4000-8000-000000000001') <> 1 THEN
    RAISE EXCEPTION 'Active admin count must exclude disabled identities';
  END IF;
  IF (SELECT count(*) FROM public.list_school_members('10000000-0000-4000-8000-000000000001')) <> 4 THEN
    RAISE EXCEPTION 'School administrator should see all four school memberships, including disabled identities';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.list_school_members('10000000-0000-4000-8000-000000000001')
    WHERE user_id = '10000000-0000-4000-8000-000000000014'
      AND account_active = false
  ) THEN
    RAISE EXCEPTION 'School administrator directory must identify disabled account state';
  END IF;
  IF (SELECT count(*) FROM public.list_school_staff('10000000-0000-4000-8000-000000000001')) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.list_school_staff('10000000-0000-4000-8000-000000000001')
       WHERE user_id = '10000000-0000-4000-8000-000000000013'
         AND role = 'teacher' AND staff_number = 'RLS-T-001'
         AND employment_status = 'active' AND membership_status = 'active'
         AND account_active = true
     ) THEN
    RAISE EXCEPTION 'School administrator staff directory must return only its teacher profile and status fields';
  END IF;
  UPDATE public.staff_profiles
     SET employment_status = 'suspended'
   WHERE school_id = '10000000-0000-4000-8000-000000000001'
     AND user_id = '10000000-0000-4000-8000-000000000013';
  IF (SELECT employment_status FROM public.staff_profiles
       WHERE school_id = '10000000-0000-4000-8000-000000000001'
         AND user_id = '10000000-0000-4000-8000-000000000013') <> 'suspended' THEN
    RAISE EXCEPTION 'School administrator must be able to update staff employment status in its school';
  END IF;
  UPDATE public.staff_profiles
     SET employment_status = 'active'
   WHERE school_id = '10000000-0000-4000-8000-000000000001'
     AND user_id = '10000000-0000-4000-8000-000000000013';
END $admin_count$;
INSERT INTO public.fee_invoices(
 id,school_id,student_id,academic_year_id,term_id,invoice_number,
 description,amount_due_pesewas,created_by
) VALUES (
 '10000000-0000-4000-8000-000000000091',
 '10000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000051',
 '10000000-0000-4000-8000-000000000031',
 '10000000-0000-4000-8000-000000000033',
 'RLS-INV-001','Term fees',125000,
 '10000000-0000-4000-8000-000000000011'
);
INSERT INTO public.fee_payments(
 id,school_id,invoice_id,student_id,amount_paid_pesewas,payment_method,
 receipt_number,received_by,operation_id,received_at_device
) VALUES (
 '10000000-0000-4000-8000-000000000092',
 '10000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000091',
 '10000000-0000-4000-8000-000000000051',
 50000,'cash','RLS-REC-001',
 '10000000-0000-4000-8000-000000000011',
 '10000000-0000-4000-8000-000000000093',now()
);

DO $fee_overpayment$
BEGIN
  BEGIN
    INSERT INTO public.fee_payments(
      school_id,invoice_id,student_id,amount_paid_pesewas,payment_method,
      receipt_number,received_by,operation_id,received_at_device
    ) VALUES (
      '10000000-0000-4000-8000-000000000001',
      '10000000-0000-4000-8000-000000000091',
      '10000000-0000-4000-8000-000000000051',
      80000,'cash','RLS-REC-OVER',
      '10000000-0000-4000-8000-000000000011',
      '10000000-0000-4000-8000-000000000095',now()
    );
    RAISE EXCEPTION 'Payment above remaining invoice balance must be rejected';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  IF (SELECT count(*) FROM public.fee_payments
      WHERE invoice_id = '10000000-0000-4000-8000-000000000091') <> 1 THEN
    RAISE EXCEPTION 'Rejected overpayment must not create a receipt';
  END IF;
END $fee_overpayment$;
 
DO $invoice_edit_guard$
BEGIN
  BEGIN
    UPDATE public.fee_invoices
       SET amount_due_pesewas = 49999
     WHERE id = '10000000-0000-4000-8000-000000000091';
    RAISE EXCEPTION 'Invoice amount below payments received must be rejected';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    UPDATE public.fee_invoices
       SET invoice_status = 'void'
     WHERE id = '10000000-0000-4000-8000-000000000091';
    RAISE EXCEPTION 'An invoice with a payment must not be voided';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  IF NOT EXISTS (
    SELECT 1 FROM public.fee_invoices
     WHERE id = '10000000-0000-4000-8000-000000000091'
       AND amount_due_pesewas = 125000
       AND invoice_status = 'issued'
  ) THEN
    RAISE EXCEPTION 'Rejected invoice edits must leave the original invoice unchanged';
  END IF;

END $invoice_edit_guard$;

-- Reverse the synthetic payment without updating or deleting its original receipt.
INSERT INTO public.fee_payment_reversals(
 id,school_id,payment_id,invoice_id,amount_reversed_pesewas,
 reason,reversed_by,operation_id
) VALUES (
 '10000000-0000-4000-8000-000000000096',
 '10000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000092',
 '10000000-0000-4000-8000-000000000091',
 50000,'Synthetic duplicate entry correction',
 '10000000-0000-4000-8000-000000000011',
 '10000000-0000-4000-8000-000000000097'
);

INSERT INTO public.audit_events(
 school_id,actor_user_id,action,entity_type,entity_id,details
) VALUES (
 '10000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000011',
 'fee_payment_reversed','fee_payment',
 '10000000-0000-4000-8000-000000000092',
 '{"reason":"Synthetic duplicate entry correction"}'::jsonb
);

DO $fee_reversal_integrity$
BEGIN
  IF (SELECT count(*) FROM public.fee_payments
      WHERE id = '10000000-0000-4000-8000-000000000092'
        AND receipt_number = 'RLS-REC-001'
        AND amount_paid_pesewas = 50000) <> 1 THEN
    RAISE EXCEPTION 'A reversal must preserve the original payment and receipt';
  END IF;
  IF (
    SELECT COALESCE(sum(fp.amount_paid_pesewas - COALESCE(fpr.amount_reversed_pesewas,0)),0)
      FROM public.fee_payments fp
      LEFT JOIN public.fee_payment_reversals fpr
        ON fpr.school_id = fp.school_id AND fpr.payment_id = fp.id
     WHERE fp.invoice_id = '10000000-0000-4000-8000-000000000091'
  ) <> 0 THEN
    RAISE EXCEPTION 'A full reversal must restore the invoice balance to its original amount';
  END IF;
  BEGIN
    INSERT INTO public.fee_payment_reversals(
      school_id,payment_id,invoice_id,amount_reversed_pesewas,
      reason,reversed_by,operation_id
    ) VALUES (
      '10000000-0000-4000-8000-000000000001',
      '10000000-0000-4000-8000-000000000092',
      '10000000-0000-4000-8000-000000000091',
      50000,'Second reversal must fail',
      '10000000-0000-4000-8000-000000000011',
      '10000000-0000-4000-8000-000000000098'
    );
    RAISE EXCEPTION 'A payment must not be reversed more than once';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  -- The app role can insert audit events but intentionally cannot read the audit table directly.
END $fee_reversal_integrity$;


INSERT INTO public.attendance_records(
 school_id,student_id,class_id,attendance_date,status,reason,
 recorded_by,recorded_by_role,operation_id,device_recorded_at
) VALUES (
 '10000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000051',
 '10000000-0000-4000-8000-000000000041',
 '2026-12-01','present',NULL,
 '10000000-0000-4000-8000-000000000011','school_admin',
 '10000000-0000-4000-8000-000000000071',now()
);
UPDATE public.student_class_enrollments
   SET end_date = '2026-12-01'
 WHERE school_id = '10000000-0000-4000-8000-000000000001'
   AND student_id = '10000000-0000-4000-8000-000000000051'
   AND class_id = '10000000-0000-4000-8000-000000000041';
INSERT INTO public.student_class_enrollments(school_id,student_id,class_id,start_date)
VALUES (
 '10000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000051',
 '10000000-0000-4000-8000-000000000044',
 '2026-12-02'
);
UPDATE public.students
   SET class_id = '10000000-0000-4000-8000-000000000044'
 WHERE school_id = '10000000-0000-4000-8000-000000000001'
   AND id = '10000000-0000-4000-8000-000000000051';
INSERT INTO public.school_announcements(
 school_id,class_id,title,body,created_by
) VALUES
 ('10000000-0000-4000-8000-000000000001',NULL,'Whole school notice','School-wide notice body','10000000-0000-4000-8000-000000000011'),
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000043','Class A2 notice','Class A2 notice body','10000000-0000-4000-8000-000000000011'),
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000044','Class A3 notice','Class A3 notice body','10000000-0000-4000-8000-000000000011');
INSERT INTO public.class_homework(
 school_id,class_id,title,instructions,created_by
) VALUES
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000043','A2 homework','Complete questions 1 to 5.','10000000-0000-4000-8000-000000000011'),
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000044','A3 homework','Read the lesson notes.','10000000-0000-4000-8000-000000000011');

INSERT INTO public.student_results(
 school_id,student_id,class_id,subject_id,term_id,assessment_name,
 score,maximum_score,teacher_comment,result_status,recorded_by,published_at
) VALUES
 ('10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000051',
  '10000000-0000-4000-8000-000000000041',
  '10000000-0000-4000-8000-000000000081',
  '10000000-0000-4000-8000-000000000033',
  'Term 1 examination',85,100,'Good progress','published',
  '10000000-0000-4000-8000-000000000011',now()),
 ('10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000053',
  '10000000-0000-4000-8000-000000000043',
  '10000000-0000-4000-8000-000000000081',
  '10000000-0000-4000-8000-000000000033',
  'Term 1 examination',72,100,'Keep practising','published',
  '10000000-0000-4000-8000-000000000011',now()),
 ('10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000053',
  '10000000-0000-4000-8000-000000000043',
  '10000000-0000-4000-8000-000000000081',
  '10000000-0000-4000-8000-000000000033',
  'Teacher-owned draft',40,50,'Awaiting review','draft',
  '10000000-0000-4000-8000-000000000011',NULL);

DO $admin_check$
BEGIN
  IF (SELECT count(*) FROM public.schools) <> 1 THEN
    RAISE EXCEPTION 'School A admin can see another school';
  END IF;
  IF (SELECT count(*) FROM public.students) <> 2 THEN
    RAISE EXCEPTION 'School A admin should see both school A students and no other school student';
  END IF;
  IF (SELECT count(*) FROM public.attendance_records) <> 1 THEN
    RAISE EXCEPTION 'School A admin should see its attendance record';
  END IF;
  IF (SELECT count(*) FROM public.fee_invoices) <> 1 OR (SELECT count(*) FROM public.fee_payments) <> 1 THEN
    RAISE EXCEPTION 'School A admin should see its invoice and payment';
  END IF;
  IF (
    SELECT count(*) FROM public.student_class_enrollments
    WHERE school_id = '10000000-0000-4000-8000-000000000001'
      AND student_id = '10000000-0000-4000-8000-000000000051'
      AND class_id = '10000000-0000-4000-8000-000000000041'
      AND start_date <= '2026-12-01'
      AND (end_date IS NULL OR end_date >= '2026-12-01')
  ) <> 1 THEN
    RAISE EXCEPTION 'Historical class enrollment must remain valid for prior attendance date';
  END IF;
  IF (SELECT count(*) FROM public.school_announcements) <> 3 THEN
    RAISE EXCEPTION 'School admin should see all announcements in its school';
  END IF;
  IF (SELECT count(*) FROM public.class_homework) <> 2 THEN
    RAISE EXCEPTION 'School admin should see all homework in its school';
  END IF;
  IF (SELECT count(*) FROM public.student_results) <> 3 THEN
    RAISE EXCEPTION 'School admin should see all school results, including drafts';
  END IF;
  -- Published results are immutable, even to their original author.
  UPDATE public.student_results
     SET score = 99
   WHERE student_id = '10000000-0000-4000-8000-000000000051'
     AND result_status = 'published';
  IF NOT FOUND THEN
    -- RLS intentionally hides published rows from UPDATE; no row may change.
    NULL;
  ELSE
    RAISE EXCEPTION 'Published results must not be editable';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.student_results
     WHERE student_id = '10000000-0000-4000-8000-000000000051'
       AND score = 85 AND result_status = 'published'
  ) THEN
    RAISE EXCEPTION 'Published result changed after a denied update';
  END IF;
  IF (SELECT count(*) FROM public.sync_operation_receipts) <> 1 THEN
    RAISE EXCEPTION 'Admin should see receipt in own school';
  END IF;
  BEGIN
    DELETE FROM public.students WHERE id = '10000000-0000-4000-8000-000000000051';
    RAISE EXCEPTION 'App role must not delete student history';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  IF (SELECT count(*) FROM public.students WHERE id = '10000000-0000-4000-8000-000000000051') <> 1 THEN
    RAISE EXCEPTION 'Student record disappeared after denied delete';
  END IF;
END $admin_check$;

SELECT set_config('app.user_id','10000000-0000-4000-8000-000000000012',true);
DO $non_admin_count$
BEGIN
  IF public.active_school_admin_count('10000000-0000-4000-8000-000000000001') <> 0 THEN
    RAISE EXCEPTION 'Non-administrators must not learn the active administrator count';
  END IF;
  IF (SELECT count(*) FROM public.list_school_members('10000000-0000-4000-8000-000000000001')) <> 0 THEN
    RAISE EXCEPTION 'Non-administrators must not view the school member directory';
  END IF;
END $non_admin_count$;
DO $guardian_scope$
BEGIN
  -- Guardian retries must be safe without granting UPDATE on their request rows.
  INSERT INTO public.guardian_link_requests(
    school_id,guardian_user_id,admission_number,learner_name
  ) VALUES (
    '10000000-0000-4000-8000-000000000001',
    '10000000-0000-4000-8000-000000000012',
    'RLS-A-1','RLS Student A'
  )
  ON CONFLICT (school_id,guardian_user_id,admission_number)
    WHERE status = 'pending'
  DO NOTHING;
  INSERT INTO public.guardian_link_requests(
    school_id,guardian_user_id,admission_number,learner_name
  ) VALUES (
    '10000000-0000-4000-8000-000000000001',
    '10000000-0000-4000-8000-000000000012',
    'RLS-A-1','Changed Name Must Not Replace Original'
  )
  ON CONFLICT (school_id,guardian_user_id,admission_number)
    WHERE status = 'pending'
  DO NOTHING;
  IF (SELECT count(*) FROM public.guardian_link_requests
      WHERE school_id = '10000000-0000-4000-8000-000000000001'
        AND guardian_user_id = '10000000-0000-4000-8000-000000000012'
        AND admission_number = 'RLS-A-1') <> 1 THEN
    RAISE EXCEPTION 'Duplicate guardian retry must not create a second pending request';
  END IF;
  IF (SELECT learner_name FROM public.guardian_link_requests
      WHERE school_id = '10000000-0000-4000-8000-000000000001'
        AND guardian_user_id = '10000000-0000-4000-8000-000000000012'
        AND admission_number = 'RLS-A-1') <> 'RLS Student A' THEN
    RAISE EXCEPTION 'Duplicate guardian retry must not overwrite the original submitted name';
  END IF;
  IF (SELECT count(*) FROM public.students) <> 1 THEN
    RAISE EXCEPTION 'Guardian should see exactly their verified child';
  END IF;
  IF (SELECT count(*) FROM public.school_announcements) <> 2 THEN
    RAISE EXCEPTION 'Guardian should see school-wide and current-class announcements only';
  END IF;
  IF EXISTS (SELECT 1 FROM public.school_announcements WHERE title = 'Class A2 notice') THEN
    RAISE EXCEPTION 'Guardian must not see another class announcement';
  END IF;
  IF (SELECT count(*) FROM public.class_homework) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.class_homework WHERE title = 'A3 homework') THEN
    RAISE EXCEPTION 'Guardian should see homework for their verified child current class only';
  END IF;
  IF (SELECT count(*) FROM public.sync_operation_receipts) <> 0 THEN
    RAISE EXCEPTION 'Guardian must not see another actor operation receipt';
  END IF;
  IF (SELECT count(*) FROM public.attendance_records) <> 1 THEN
    RAISE EXCEPTION 'Guardian should see attendance for their verified child';
  END IF;
  IF (SELECT count(*) FROM public.fee_invoices) <> 1 OR (SELECT count(*) FROM public.fee_payments) <> 1 THEN
    RAISE EXCEPTION 'Guardian should see fees and payments for their verified child';
  END IF;
  IF (SELECT count(*) FROM public.fee_payment_reversals) <> 1 THEN
    RAISE EXCEPTION 'Guardian should see reversal entries for the verified child when calculating balances';
  END IF;
  IF (
    SELECT COALESCE(sum(fp.amount_paid_pesewas - COALESCE(fpr.amount_reversed_pesewas,0)),0)
      FROM public.fee_payments fp
      LEFT JOIN public.fee_payment_reversals fpr
        ON fpr.school_id = fp.school_id AND fpr.payment_id = fp.id
     WHERE fp.invoice_id = '10000000-0000-4000-8000-000000000091'
  ) <> 0 THEN
    RAISE EXCEPTION 'Guardian invoice balance must reflect the full payment reversal';
  END IF;
  IF (SELECT count(*) FROM public.student_results) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.student_results WHERE student_id = '10000000-0000-4000-8000-000000000051' AND result_status = 'published') THEN
    RAISE EXCEPTION 'Guardian should see published results for the verified child only';
  END IF;
  IF (
    SELECT count(*)
      FROM public.student_results r
      JOIN public.subjects sub
        ON sub.school_id = r.school_id AND sub.id = r.subject_id
     WHERE r.student_id = '10000000-0000-4000-8000-000000000051'
  ) <> 1 THEN
    RAISE EXCEPTION 'Guardian must see subject names for the linked child published results';
  END IF;
  BEGIN
    INSERT INTO public.fee_payments(
      school_id,invoice_id,student_id,amount_paid_pesewas,payment_method,
      receipt_number,received_by,operation_id,received_at_device
    ) VALUES (
      '10000000-0000-4000-8000-000000000001',
      '10000000-0000-4000-8000-000000000091',
      '10000000-0000-4000-8000-000000000051',100,'cash','GUARDIAN-REC',
      '10000000-0000-4000-8000-000000000012',
      '10000000-0000-4000-8000-000000000094',now()
    );
    RAISE EXCEPTION 'Guardian must not record fee payments';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    INSERT INTO public.attendance_records(
      school_id,student_id,class_id,attendance_date,status,recorded_by,
      recorded_by_role,operation_id,device_recorded_at
    ) VALUES (
      '10000000-0000-4000-8000-000000000001',
      '10000000-0000-4000-8000-000000000051',
      '10000000-0000-4000-8000-000000000041',
      '2026-12-02','present',
      '10000000-0000-4000-8000-000000000012','guardian',
      '10000000-0000-4000-8000-000000000072',now()
    );
    RAISE EXCEPTION 'Guardian must not create attendance records';
  EXCEPTION WHEN check_violation OR foreign_key_violation OR insufficient_privilege THEN NULL;
  END;
  BEGIN
    INSERT INTO public.sync_operation_receipts(
      operation_id,school_id,actor_user_id,operation_type,payload_sha256,outcome_status,outcome_json
    ) VALUES (
      '10000000-0000-4000-8000-000000000062',
      '10000000-0000-4000-8000-000000000001',
      '10000000-0000-4000-8000-000000000012',
      'attendance.create',repeat('b',64),'accepted','{"status":"accepted"}'::jsonb
    );
    RAISE EXCEPTION 'Guardian must not create sync receipts';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  IF NOT EXISTS (
    SELECT 1 FROM public.students
    WHERE id = '10000000-0000-4000-8000-000000000051'
  ) THEN
    RAISE EXCEPTION 'Guardian cannot see verified linked child';
  END IF;
END $guardian_scope$;

SELECT set_config('app.user_id','10000000-0000-4000-8000-000000000013',true);
DO $teacher_scope$
DECLARE
  affected_rows integer;
BEGIN
  UPDATE public.staff_profiles
     SET employment_status = 'left'
   WHERE school_id = '10000000-0000-4000-8000-000000000001'
     AND user_id = '10000000-0000-4000-8000-000000000013';
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows <> 0 THEN
    RAISE EXCEPTION 'Teacher must not change staff employment status';
  END IF;
  IF (SELECT count(*) FROM public.list_school_staff('10000000-0000-4000-8000-000000000001')) <> 0 THEN
    RAISE EXCEPTION 'Teachers must not read the administrator staff directory';
  END IF;
  IF (SELECT count(*) FROM public.students) <> 1 THEN
    RAISE EXCEPTION 'Teacher must see only students in assigned classes';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.students
    WHERE id = '10000000-0000-4000-8000-000000000053'
  ) THEN
    RAISE EXCEPTION 'Teacher cannot see a student in the assigned class';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.students
    WHERE id = '10000000-0000-4000-8000-000000000051'
  ) THEN
    RAISE EXCEPTION 'Teacher can see a student outside assigned classes';
  END IF;
  IF (SELECT count(*) FROM public.school_classes) <> 1 THEN
    RAISE EXCEPTION 'Teacher must see only assigned classes';
  END IF;
  INSERT INTO public.attendance_records(
    school_id,student_id,class_id,attendance_date,status,recorded_by,
    recorded_by_role,operation_id,device_recorded_at
  ) VALUES (
    '10000000-0000-4000-8000-000000000001',
    '10000000-0000-4000-8000-000000000053',
    '10000000-0000-4000-8000-000000000043',
    '2026-12-02','present',
    '10000000-0000-4000-8000-000000000013','teacher',
    '10000000-0000-4000-8000-000000000073',now()
  );
  BEGIN
    INSERT INTO public.attendance_records(
      school_id,student_id,class_id,attendance_date,status,recorded_by,
      recorded_by_role,operation_id,device_recorded_at
    ) VALUES (
      '10000000-0000-4000-8000-000000000001',
      '10000000-0000-4000-8000-000000000051',
      '10000000-0000-4000-8000-000000000044',
      '2026-12-03','present',
      '10000000-0000-4000-8000-000000000013','teacher',
      '10000000-0000-4000-8000-000000000074',now()
    );
    RAISE EXCEPTION 'Teacher must not record attendance outside assigned classes';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  IF (SELECT count(*) FROM public.attendance_records) <> 1 THEN
    RAISE EXCEPTION 'Teacher should only see attendance in assigned classes';
  END IF;
  IF (SELECT count(*) FROM public.school_announcements) <> 2
     OR NOT EXISTS (SELECT 1 FROM public.school_announcements WHERE title = 'Class A2 notice')
     OR EXISTS (SELECT 1 FROM public.school_announcements WHERE title = 'Class A3 notice') THEN
    RAISE EXCEPTION 'Teacher should see school-wide and assigned-class announcements only';
  END IF;
  IF (SELECT count(*) FROM public.class_homework) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.class_homework WHERE title = 'A2 homework') THEN
    RAISE EXCEPTION 'Teacher should see homework for assigned classes only';
  END IF;
  IF (SELECT count(*) FROM public.student_results) <> 2
     OR NOT EXISTS (SELECT 1 FROM public.student_results WHERE student_id = '10000000-0000-4000-8000-000000000053') THEN
    RAISE EXCEPTION 'Teacher should see results only for the assigned class and subject';
  END IF;
  -- A teacher cannot take ownership of or edit another staff member's draft.
  BEGIN
    UPDATE public.student_results
       SET score = 45
     WHERE assessment_name = 'Teacher-owned draft';
    RAISE EXCEPTION 'Teacher must not edit a draft recorded by another user';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  IF NOT EXISTS (
    SELECT 1 FROM public.student_results
     WHERE assessment_name = 'Teacher-owned draft'
       AND score = 40 AND result_status = 'draft'
       AND recorded_by = '10000000-0000-4000-8000-000000000011'
  ) THEN
    RAISE EXCEPTION 'Another staff member changed the original draft';
  END IF;
  IF (SELECT count(*) FROM public.fee_invoices) <> 0 OR (SELECT count(*) FROM public.fee_payments) <> 0 THEN
    RAISE EXCEPTION 'Teacher must not see financial records';
  END IF;
  IF (SELECT count(*) FROM public.fee_payment_reversals) <> 0 THEN
    RAISE EXCEPTION 'Teacher must not see financial payment reversals';
  END IF;
END $teacher_scope$;

SELECT set_config('app.user_id','20000000-0000-4000-8000-000000000021',true);
DO $$
DECLARE
  affected_rows integer;
BEGIN
  UPDATE public.staff_profiles
     SET employment_status = 'left'
   WHERE school_id = '10000000-0000-4000-8000-000000000001'
     AND user_id = '10000000-0000-4000-8000-000000000013';
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows <> 0 THEN
    RAISE EXCEPTION 'School B admin must not change School A staff employment status';
  END IF;
  IF (SELECT count(*) FROM public.list_school_staff('10000000-0000-4000-8000-000000000001')) <> 0 THEN
    RAISE EXCEPTION 'School B admin must not read School A staff directory';
  END IF;
  IF (SELECT count(*) FROM public.students) <> 1 THEN
    RAISE EXCEPTION 'School B admin can see another school student';
  END IF;
  IF (SELECT count(*) FROM public.attendance_records) <> 0 THEN
    RAISE EXCEPTION 'School B admin can see another school attendance';
  END IF;
END $$;

RESET ROLE;
ROLLBACK;
