-- Schema, permission and trigger smoke tests for fee payment reversals.
-- Real synthetic transaction and RLS behavior is exercised in 0002_row_level_security.sql.
\set ON_ERROR_STOP on
DO $$
DECLARE
  reversal_function text;
  payment_guard_function text;
BEGIN
  IF to_regclass('public.fee_payment_reversals') IS NULL THEN
    RAISE EXCEPTION 'Migration 0017 must create fee_payment_reversals';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'fee_payment_reversals'
       AND column_name = 'amount_reversed_pesewas'
       AND data_type = 'bigint'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'fee_payment_reversals'
       AND column_name = 'reason'
       AND is_nullable = 'NO'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public'
       AND table_name = 'fee_payment_reversals'
       AND column_name = 'operation_id'
       AND is_nullable = 'NO'
  ) THEN
    RAISE EXCEPTION 'Reversal amount, reason and idempotency columns are required';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.fee_payment_reversals'::regclass
       AND contype = 'u'
       AND pg_get_constraintdef(oid) LIKE '%(payment_id)%'
  ) THEN
    RAISE EXCEPTION 'A recorded payment must have at most one full reversal';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
     WHERE tgrelid = 'public.fee_payment_reversals'::regclass
       AND tgname = 'fee_payment_reversal_validate'
       AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'A database trigger must validate reversal amount and invoice';
  END IF;

  SELECT pg_get_functiondef(p.oid) INTO reversal_function
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'validate_fee_payment_reversal_insert';
  IF reversal_function IS NULL
     OR reversal_function NOT LIKE '%amount_reversed_pesewas%'
     OR reversal_function NOT LIKE '%FOR UPDATE%' THEN
    RAISE EXCEPTION 'Reversal trigger must lock the payment and require a full amount';
  END IF;

  SELECT pg_get_functiondef(p.oid) INTO payment_guard_function
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'validate_fee_payment_insert';
  IF payment_guard_function IS NULL
     OR payment_guard_function NOT LIKE '%fee_payment_reversals%'
     OR payment_guard_function NOT LIKE '%amount_reversed_pesewas%' THEN
    RAISE EXCEPTION 'The payment balance guard must subtract reversed amounts';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_class
     WHERE oid = 'public.fee_payment_reversals'::regclass
       AND relrowsecurity = true
  ) THEN
    RAISE EXCEPTION 'RLS must be enabled for payment reversals';
  END IF;

  IF NOT has_table_privilege('school_app_api','public.fee_payment_reversals','SELECT')
     OR NOT has_table_privilege('school_app_api','public.fee_payment_reversals','INSERT')
     OR has_table_privilege('school_app_api','public.fee_payment_reversals','UPDATE')
     OR has_table_privilege('school_app_api','public.fee_payment_reversals','DELETE') THEN
    RAISE EXCEPTION 'The API role must read and insert reversals but not update or delete them';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public'
       AND tablename = 'fee_payment_reversals'
       AND policyname = 'fee_payment_reversals_read_admin'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public'
       AND tablename = 'fee_payment_reversals'
       AND policyname = 'fee_payment_reversals_insert_admin'
  ) THEN
    RAISE EXCEPTION 'Reversal read and insert policies must be present';
  END IF;
END $$;
