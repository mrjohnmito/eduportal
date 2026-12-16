CREATE OR REPLACE FUNCTION public.can_read_school_settings(_school_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles
    WHERE user_id = auth.uid()
      AND (
        role = 'super_admin'::public.app_role
        OR (
          school_id = _school_id
          AND role IN (
            'admin'::public.app_role,
            'teacher'::public.app_role,
            'accountant'::public.app_role
          )
        )
      )
  );
$$;

REVOKE ALL ON FUNCTION public.can_read_school_settings(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_read_school_settings(uuid) TO authenticated;

DROP POLICY IF EXISTS "Anyone can view settings" ON public.school_settings;
DROP POLICY IF EXISTS "Anyone can view school settings by school" ON public.school_settings;
DROP POLICY IF EXISTS "Users can view their school settings" ON public.school_settings;
DROP POLICY IF EXISTS "Authenticated users can view their school settings" ON public.school_settings;
DROP POLICY IF EXISTS "Public can view school settings" ON public.school_settings;
DROP POLICY IF EXISTS settings_public_read ON public.school_settings;
DROP POLICY IF EXISTS settings_school_read ON public.school_settings;

CREATE POLICY settings_school_read ON public.school_settings
FOR SELECT TO authenticated
USING (public.can_read_school_settings(school_id));
