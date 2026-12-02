-- Append-only idempotency receipts for offline sync operations.
-- The trusted API stores the final outcome in the same transaction as the
-- business change. A repeated operation_id returns this stored outcome.
BEGIN;

CREATE TABLE public.sync_operation_receipts (
  operation_id uuid PRIMARY KEY,
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE RESTRICT,
  actor_user_id uuid NOT NULL REFERENCES public.user_accounts(id) ON DELETE RESTRICT,
  operation_type text NOT NULL,
  payload_sha256 char(64) NOT NULL CHECK (payload_sha256 ~ '^[0-9a-f]{64}$'),
  outcome_status text NOT NULL CHECK (outcome_status IN ('accepted','rejected','conflict')),
  outcome_json jsonb NOT NULL,
  server_created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, operation_id)
);

CREATE INDEX idx_sync_receipts_actor_time
  ON public.sync_operation_receipts(school_id, actor_user_id, server_created_at DESC);

ALTER TABLE public.sync_operation_receipts ENABLE ROW LEVEL SECURITY;

CREATE POLICY sync_receipts_read_actor_or_admin
  ON public.sync_operation_receipts
  FOR SELECT TO school_app_api
  USING (
    actor_user_id = public.request_user_id()
    OR public.has_school_role(school_id, ARRAY['school_admin'])
  );

CREATE POLICY sync_receipts_insert_actor
  ON public.sync_operation_receipts
  FOR INSERT TO school_app_api
  WITH CHECK (
    actor_user_id = public.request_user_id()
    AND public.has_school_role(school_id, ARRAY['school_admin','teacher','staff'])
  );

GRANT SELECT, INSERT ON public.sync_operation_receipts TO school_app_api;

COMMIT;
