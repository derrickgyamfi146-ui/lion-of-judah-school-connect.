-- Serialize payment acceptance per invoice and reject overpayments at the database boundary.
-- The API should still perform a friendly balance check and audit the outcome.
BEGIN;

CREATE OR REPLACE FUNCTION public.validate_fee_payment_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  invoice_amount bigint;
  already_paid bigint;
  invoice_student uuid;
  invoice_state text;
BEGIN
  SELECT fi.amount_due_pesewas, fi.student_id, fi.invoice_status
    INTO invoice_amount, invoice_student, invoice_state
    FROM public.fee_invoices fi
   WHERE fi.school_id = NEW.school_id
     AND fi.id = NEW.invoice_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invoice not found' USING ERRCODE = 'foreign_key_violation';
  END IF;

  IF invoice_student <> NEW.student_id THEN
    RAISE EXCEPTION 'Payment student does not match invoice'
      USING ERRCODE = 'check_violation';
  END IF;

  IF invoice_state <> 'issued' THEN
    RAISE EXCEPTION 'Payments can only be recorded against issued invoices'
      USING ERRCODE = 'check_violation';
  END IF;

  SELECT COALESCE(sum(fp.amount_paid_pesewas), 0)
    INTO already_paid
    FROM public.fee_payments fp
   WHERE fp.school_id = NEW.school_id
     AND fp.invoice_id = NEW.invoice_id;

  IF already_paid + NEW.amount_paid_pesewas > invoice_amount THEN
    RAISE EXCEPTION 'Payment exceeds invoice balance'
      USING ERRCODE = 'check_violation';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.validate_fee_payment_insert() FROM PUBLIC;

CREATE TRIGGER fee_payment_balance_guard
BEFORE INSERT ON public.fee_payments
FOR EACH ROW EXECUTE FUNCTION public.validate_fee_payment_insert();

COMMIT;
