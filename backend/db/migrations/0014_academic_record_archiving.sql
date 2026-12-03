-- Add reversible archive state without deleting academic history.
BEGIN;

ALTER TABLE public.academic_years
  DROP CONSTRAINT IF EXISTS academic_years_status_check;
ALTER TABLE public.academic_years
  ADD CONSTRAINT academic_years_status_check
  CHECK (status IN ('planned', 'active', 'completed', 'archived'));

ALTER TABLE public.terms
  ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true;

-- Audit history is append-only; archive/reactivate operations are recorded
-- by the trusted API in the same transaction as the state change.
COMMIT;
