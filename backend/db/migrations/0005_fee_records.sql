-- School fee invoices and append-only manual payment records.
-- Amounts are integer pesewas; no payment gateway or MoMo integration is implied.
BEGIN;

ALTER TABLE public.terms
  ADD CONSTRAINT terms_school_id_year_unique UNIQUE (school_id, id, academic_year_id);

CREATE TABLE public.fee_invoices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  student_id uuid NOT NULL,
  academic_year_id uuid NOT NULL,
  term_id uuid NOT NULL,
  invoice_number text NOT NULL,
  description text NOT NULL CHECK (length(trim(description)) BETWEEN 1 AND 240),
  amount_due_pesewas bigint NOT NULL CHECK (amount_due_pesewas >= 0),
  currency char(3) NOT NULL DEFAULT 'GHS' CHECK (currency = 'GHS'),
  due_date date,
  invoice_status text NOT NULL DEFAULT 'issued'
    CHECK (invoice_status IN ('draft','issued','void')),
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, student_id)
    REFERENCES public.students(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, academic_year_id)
    REFERENCES public.academic_years(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, term_id, academic_year_id)
    REFERENCES public.terms(school_id, id, academic_year_id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, created_by)
    REFERENCES public.school_memberships(school_id, user_id) ON DELETE RESTRICT,
  UNIQUE (school_id, id),
  UNIQUE (school_id, invoice_number),
  CHECK (invoice_status <> 'issued' OR amount_due_pesewas > 0)
);

CREATE INDEX idx_fee_invoices_school_student
  ON public.fee_invoices(school_id, student_id, created_at DESC);

CREATE TABLE public.fee_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  invoice_id uuid NOT NULL,
  student_id uuid NOT NULL,
  amount_paid_pesewas bigint NOT NULL CHECK (amount_paid_pesewas > 0),
  currency char(3) NOT NULL DEFAULT 'GHS' CHECK (currency = 'GHS'),
  payment_method text NOT NULL
    CHECK (payment_method IN ('cash','bank_transfer','mobile_money_manual','cheque','other')),
  receipt_number text NOT NULL,
  reference_note text CHECK (reference_note IS NULL OR length(reference_note) <= 240),
  received_by uuid NOT NULL,
  operation_id uuid NOT NULL UNIQUE,
  received_at_device timestamptz NOT NULL,
  server_created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, invoice_id)
    REFERENCES public.fee_invoices(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, student_id)
    REFERENCES public.students(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, received_by)
    REFERENCES public.school_memberships(school_id, user_id) ON DELETE RESTRICT,
  UNIQUE (school_id, receipt_number)
);

CREATE INDEX idx_fee_payments_school_invoice
  ON public.fee_payments(school_id, invoice_id, server_created_at DESC);

ALTER TABLE public.fee_invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_payments ENABLE ROW LEVEL SECURITY;

CREATE POLICY fee_invoices_read_scope ON public.fee_invoices
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR public.is_verified_guardian(school_id, student_id)
  );
CREATE POLICY fee_invoices_admin_insert ON public.fee_invoices
  FOR INSERT TO school_app_api
  WITH CHECK (
    created_by = public.request_user_id()
    AND public.has_school_role(school_id, ARRAY['school_admin'])
  );
CREATE POLICY fee_invoices_admin_update ON public.fee_invoices
  FOR UPDATE TO school_app_api
  USING (public.has_school_role(school_id, ARRAY['school_admin']))
  WITH CHECK (public.has_school_role(school_id, ARRAY['school_admin']));

CREATE POLICY fee_payments_read_scope ON public.fee_payments
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR public.is_verified_guardian(school_id, student_id)
  );
CREATE POLICY fee_payments_admin_insert ON public.fee_payments
  FOR INSERT TO school_app_api
  WITH CHECK (
    received_by = public.request_user_id()
    AND public.has_school_role(school_id, ARRAY['school_admin'])
    AND EXISTS (
      SELECT 1 FROM public.fee_invoices fi
      WHERE fi.school_id = fee_payments.school_id
        AND fi.id = fee_payments.invoice_id
        AND fi.student_id = fee_payments.student_id
        AND fi.invoice_status = 'issued'
    )
  );

GRANT SELECT, INSERT, UPDATE ON public.fee_invoices TO school_app_api;
GRANT SELECT, INSERT ON public.fee_payments TO school_app_api;
REVOKE DELETE, TRUNCATE ON public.fee_invoices, public.fee_payments FROM school_app_api;
REVOKE UPDATE ON public.fee_payments FROM school_app_api;

COMMIT;
