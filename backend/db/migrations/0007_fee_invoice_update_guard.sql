-- Prevent edits that would invalidate already-issued fee payment history.
-- Invoice UPDATE takes a row lock before this trigger checks its payment total.
BEGIN;

CREATE OR REPLACE FUNCTION public.validate_fee_invoice_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  already_paid bigint;
BEGIN
  SELECT COALESCE(sum(fp.amount_paid_pesewas), 0)
    INTO already_paid
    FROM public.fee_payments fp
   WHERE fp.school_id = OLD.school_id
     AND fp.invoice_id = OLD.id;

  IF already_paid > 0 AND (
    NEW.school_id <> OLD.school_id
    OR NEW.student_id <> OLD.student_id
  ) THEN
    RAISE EXCEPTION 'An invoice with payments cannot be reassigned'
      USING ERRCODE = 'check_violation';
  END IF;

  IF already_paid > NEW.amount_due_pesewas THEN
    RAISE EXCEPTION 'Invoice amount cannot be reduced below payments already received'
      USING ERRCODE = 'check_violation';
  END IF;

  IF already_paid > 0 AND NEW.invoice_status <> 'issued' THEN
    RAISE EXCEPTION 'An invoice with payments cannot be moved out of issued status'
      USING ERRCODE = 'check_violation';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.validate_fee_invoice_update() FROM PUBLIC;

CREATE TRIGGER fee_invoice_payment_history_guard
BEFORE UPDATE ON public.fee_invoices
FOR EACH ROW EXECUTE FUNCTION public.validate_fee_invoice_update();

COMMIT;
