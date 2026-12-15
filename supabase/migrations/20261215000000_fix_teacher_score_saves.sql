CREATE UNIQUE INDEX IF NOT EXISTS scores_school_student_class_subject_unique
  ON public.scores (school_id, student_id, class_level, subject);

CREATE OR REPLACE FUNCTION public.can_manage_score(
  _school_id uuid,
  _student_id uuid,
  _class_level text
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT auth.uid() IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM public.students s
      WHERE s.id = _student_id
        AND s.school_id = _school_id
        AND regexp_replace(lower(btrim(s.class_level)), '[^a-z0-9]+', '', 'g')
            = regexp_replace(lower(btrim(_class_level)), '[^a-z0-9]+', '', 'g')
    )
    AND (
      EXISTS (
        SELECT 1
        FROM public.user_roles ur
        WHERE ur.user_id = auth.uid()
          AND ur.role = 'super_admin'::public.app_role
      )
      OR EXISTS (
        SELECT 1
        FROM public.user_roles ur
        WHERE ur.user_id = auth.uid()
          AND ur.school_id = _school_id
          AND ur.role = 'admin'::public.app_role
      )
      OR EXISTS (
        SELECT 1
        FROM public.user_roles ur
        JOIN public.teachers t
          ON t.auth_user_id = ur.user_id
         AND t.school_id = ur.school_id
        JOIN public.teacher_class_assignments a
          ON a.teacher_id = t.id
         AND a.school_id = t.school_id
        JOIN public.classes c
          ON c.id = a.class_id
         AND c.school_id = a.school_id
        JOIN public.students s
          ON s.id = _student_id
         AND s.school_id = _school_id
        WHERE ur.user_id = auth.uid()
          AND ur.school_id = _school_id
          AND ur.role = 'teacher'::public.app_role
          AND t.school_id = _school_id
          AND regexp_replace(lower(btrim(c.name)), '[^a-z0-9]+', '', 'g')
              = regexp_replace(lower(btrim(_class_level)), '[^a-z0-9]+', '', 'g')
          AND regexp_replace(lower(btrim(s.class_level)), '[^a-z0-9]+', '', 'g')
              = regexp_replace(lower(btrim(_class_level)), '[^a-z0-9]+', '', 'g')
      )
    );
$$;

REVOKE ALL ON FUNCTION public.can_manage_score(uuid, uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_manage_score(uuid, uuid, text) TO authenticated;

DROP POLICY IF EXISTS "Anyone can view scores" ON public.scores;
DROP POLICY IF EXISTS "Public can view scores" ON public.scores;
DROP POLICY IF EXISTS "Users can view scores in their school" ON public.scores;
DROP POLICY IF EXISTS "Authenticated users can view scores in their school" ON public.scores;
DROP POLICY IF EXISTS scores_school_read ON public.scores;
DROP POLICY IF EXISTS "Anyone can insert scores" ON public.scores;
DROP POLICY IF EXISTS "Public can insert scores" ON public.scores;
DROP POLICY IF EXISTS "Users can insert scores in their school" ON public.scores;
DROP POLICY IF EXISTS "Authenticated users can insert scores in their school" ON public.scores;
DROP POLICY IF EXISTS "Anyone can update scores" ON public.scores;
DROP POLICY IF EXISTS "Public can update scores" ON public.scores;
DROP POLICY IF EXISTS "Users can update scores in their school" ON public.scores;
DROP POLICY IF EXISTS "Authenticated users can update scores in their school" ON public.scores;
DROP POLICY IF EXISTS "Anyone can delete scores" ON public.scores;
DROP POLICY IF EXISTS "Public can delete scores" ON public.scores;
DROP POLICY IF EXISTS "Admins can delete scores in their school" ON public.scores;
DROP POLICY IF EXISTS scores_school_manage ON public.scores;
DROP POLICY IF EXISTS scores_school_insert ON public.scores;
DROP POLICY IF EXISTS scores_school_update ON public.scores;
DROP POLICY IF EXISTS scores_school_delete ON public.scores;

CREATE POLICY scores_school_read
ON public.scores FOR SELECT TO authenticated
USING (public.can_manage_score(school_id, student_id, class_level));

CREATE POLICY scores_school_insert
ON public.scores FOR INSERT TO authenticated
WITH CHECK (public.can_manage_score(school_id, student_id, class_level));

CREATE POLICY scores_school_update
ON public.scores FOR UPDATE TO authenticated
USING (public.can_manage_score(school_id, student_id, class_level))
WITH CHECK (public.can_manage_score(school_id, student_id, class_level));

CREATE POLICY scores_school_delete
ON public.scores FOR DELETE TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.user_roles ur
    WHERE ur.user_id = auth.uid()
      AND (
        ur.role = 'super_admin'::public.app_role
        OR (ur.role = 'admin'::public.app_role AND ur.school_id = scores.school_id)
      )
  )
);
