-- School announcements and class homework with tenant and recipient scoping.
BEGIN;

CREATE TABLE public.school_announcements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE RESTRICT,
  class_id uuid,
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 180),
  body text NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 8000),
  published_at timestamptz NOT NULL DEFAULT now(),
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, class_id)
    REFERENCES public.school_classes(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, created_by)
    REFERENCES public.school_memberships(school_id, user_id) ON DELETE RESTRICT,
  UNIQUE (school_id, id)
);
CREATE INDEX idx_announcements_school_published
  ON public.school_announcements(school_id, published_at DESC);
CREATE INDEX idx_announcements_school_class_published
  ON public.school_announcements(school_id, class_id, published_at DESC);

ALTER TABLE public.school_announcements ENABLE ROW LEVEL SECURITY;
CREATE POLICY announcements_read_scope ON public.school_announcements
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR (
      class_id IS NULL
      AND (
        public.has_school_role(school_id, ARRAY['teacher','staff'])
        OR EXISTS (
          SELECT 1 FROM public.students st
          WHERE st.school_id = school_announcements.school_id
            AND public.is_verified_guardian(st.school_id, st.id)
        )
      )
    )
    OR (
      class_id IS NOT NULL
      AND (
        public.is_assigned_teacher(school_id, class_id)
        OR EXISTS (
          SELECT 1 FROM public.students st
          WHERE st.school_id = school_announcements.school_id
            AND st.class_id = school_announcements.class_id
            AND public.is_verified_guardian(st.school_id, st.id)
        )
      )
    )
  );
CREATE POLICY announcements_insert_scope ON public.school_announcements
  FOR INSERT TO school_app_api
  WITH CHECK (
    created_by = public.request_user_id()
    AND (
      (class_id IS NULL AND public.has_school_role(school_id, ARRAY['school_admin']))
      OR (class_id IS NOT NULL AND (
        public.has_school_role(school_id, ARRAY['school_admin'])
        OR public.is_assigned_teacher(school_id, class_id)
      ))
    )
  );
GRANT SELECT, INSERT ON public.school_announcements TO school_app_api;
REVOKE UPDATE, DELETE, TRUNCATE ON public.school_announcements FROM school_app_api;

CREATE TABLE public.class_homework (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL,
  class_id uuid NOT NULL,
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 180),
  instructions text NOT NULL CHECK (length(trim(instructions)) BETWEEN 1 AND 8000),
  due_date date,
  published_at timestamptz NOT NULL DEFAULT now(),
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (school_id, class_id)
    REFERENCES public.school_classes(school_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (school_id, created_by)
    REFERENCES public.school_memberships(school_id, user_id) ON DELETE RESTRICT,
  UNIQUE (school_id, id)
);
CREATE INDEX idx_homework_school_class_published
  ON public.class_homework(school_id, class_id, published_at DESC);

ALTER TABLE public.class_homework ENABLE ROW LEVEL SECURITY;
CREATE POLICY homework_read_scope ON public.class_homework
  FOR SELECT TO school_app_api
  USING (
    public.has_school_role(school_id, ARRAY['school_admin'])
    OR public.is_assigned_teacher(school_id, class_id)
    OR EXISTS (
      SELECT 1 FROM public.students st
      WHERE st.school_id = class_homework.school_id
        AND st.class_id = class_homework.class_id
        AND public.is_verified_guardian(st.school_id, st.id)
    )
  );
CREATE POLICY homework_insert_scope ON public.class_homework
  FOR INSERT TO school_app_api
  WITH CHECK (
    created_by = public.request_user_id()
    AND (
      public.has_school_role(school_id, ARRAY['school_admin'])
      OR public.is_assigned_teacher(school_id, class_id)
    )
  );
GRANT SELECT, INSERT ON public.class_homework TO school_app_api;
REVOKE UPDATE, DELETE, TRUNCATE ON public.class_homework FROM school_app_api;

COMMIT;
