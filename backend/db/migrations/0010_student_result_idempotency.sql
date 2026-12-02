-- Stable client operation IDs make offline result sync safe to retry.
BEGIN;

ALTER TABLE public.student_results
  ADD COLUMN IF NOT EXISTS operation_id uuid;

CREATE UNIQUE INDEX IF NOT EXISTS idx_student_results_operation
  ON public.student_results(school_id, operation_id)
  WHERE operation_id IS NOT NULL;

COMMIT;
