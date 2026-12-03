-- Full, audited reversals for manually recorded fee payments.
-- The original payment and receipt remain immutable; the reversal restores invoice balance.
BEGIN;

-- A composite foreign key keeps the reversal payment in the same school.
-- The existing UUID primary key guarantees this pair is unique in practice.
ALTER TABLE public.fee_payments
  ADD CONSTRAINT fee_payments_school_id_id_unique UNIQUE (school_id, id);

CREATE TABLE public.fee_payment_reversals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  payment_id uuid NOT NULL,
  invoice_id uuid NOT NULL,
  amount_reversed_pesewas bigint NOT NULL CHECK (amount_reversed_pesewas > 0),
  reason text NOT NULL CHECK (length(trim(reason)) BETWEEN 3 AND 500),
  reversed_by uuid NOT NULL,
  operation_id uuid NOT NULL UNIQUE,
  server_created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, payment_id)
    REFERENCES public.fee_payments(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, invoice_id)
    REFERENCES public.fee_invoices(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, reversed_by)
    REFERENCES public.school_memberships(school_id, user_id) ON DELETE RESTRICT,
  UNIQUE (school_id, id),
  UNIQUE (payment_id)
);

CREATE INDEX idx_fee_payment_reversals_school_invoice
  ON public.fee_payment_reversals(school_id, invoice_id, server_created_at DESC);

ALTER TABLE public.fee_payment_reversals ENABLE ROW LEVEL SECURITY;

CREATE POLICY fee_payment_reversals_read_admin
  ON public.fee_payment_reversals
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR EXISTS (
      SELECT 1
        FROM public.fee_payments fp
       WHERE fp.school_id = fee_payment_reversals.school_id
         AND fp.id = fee_payment_reversals.payment_id
         AND public.is_verified_guardian(fp.school_id, fp.student_id)
    )
  );

CREATE POLICY fee_payment_reversals_insert_admin
  ON public.fee_payment_reversals
  FOR INSERT TO school_app_api
  WITH CHECK (
    reversed_by = public.request_user_id()
    AND public.has_school_role(school_id, ARRAY['school_admin'])
  );

GRANT SELECT, INSERT ON public.fee_payment_reversals TO school_app_api;
REVOKE UPDATE, DELETE, TRUNCATE ON public.fee_payment_reversals FROM school_app_api;

CREATE OR REPLACE FUNCTION public.validate_fee_payment_reversal_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  payment_invoice uuid;
  payment_amount bigint;
BEGIN
  SELECT fp.invoice_id, fp.amount_paid_pesewas
    INTO payment_invoice, payment_amount
    FROM public.fee_payments fp
   WHERE fp.school_id = NEW.school_id
     AND fp.id = NEW.payment_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Original payment not found' USING ERRCODE = 'foreign_key_violation';
  END IF;

  IF payment_invoice <> NEW.invoice_id THEN
    RAISE EXCEPTION 'Reversal invoice does not match original payment'
      USING ERRCODE = 'check_violation';
  END IF;

  IF payment_amount <> NEW.amount_reversed_pesewas THEN
    RAISE EXCEPTION 'A reversal must reverse the full original payment amount'
      USING ERRCODE = 'check_violation';
  END IF;

  PERFORM 1
    FROM public.fee_invoices fi
   WHERE fi.school_id = NEW.school_id
     AND fi.id = NEW.invoice_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invoice not found' USING ERRCODE = 'foreign_key_violation';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.validate_fee_payment_reversal_insert() FROM PUBLIC;

CREATE TRIGGER fee_payment_reversal_validate
BEFORE INSERT ON public.fee_payment_reversals
FOR EACH ROW EXECUTE FUNCTION public.validate_fee_payment_reversal_insert();

-- New payments are checked against net paid value, after any full reversals.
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

  SELECT COALESCE(sum(fp.amount_paid_pesewas - COALESCE(fpr.amount_reversed_pesewas, 0)), 0)
    INTO already_paid
    FROM public.fee_payments fp
    LEFT JOIN public.fee_payment_reversals fpr
      ON fpr.school_id = fp.school_id AND fpr.payment_id = fp.id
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

COMMIT;
