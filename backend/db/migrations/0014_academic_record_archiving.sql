-- Reversible archive markers preserve each academic record's prior status.
BEGIN;

ALTER TABLE public.academic_years
  ADD COLUMN IF NOT EXISTS archived_at timestamptz;

ALTER TABLE public.terms
  ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS archived_at timestamptz;

-- Classes and subjects already have is_active. No records or foreign keys
-- are deleted; audit events are written by the API with each state change.
COMMIT;
