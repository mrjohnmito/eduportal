CREATE OR REPLACE FUNCTION public.can_manage_school_settings(_school_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1
    FROM public.user_roles
    WHERE user_id = auth.uid()
      AND (
        role = 'super_admin'::public.app_role
        OR (role = 'admin'::public.app_role AND school_id = _school_id)
      )
  );
$$;

REVOKE ALL ON FUNCTION public.can_manage_school_settings(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_manage_school_settings(uuid) TO authenticated;

DROP POLICY IF EXISTS "Admins can update settings" ON public.school_settings;
DROP POLICY IF EXISTS "Admins can update their school settings" ON public.school_settings;
DROP POLICY IF EXISTS "Admins can insert their school settings" ON public.school_settings;
DROP POLICY IF EXISTS "Public can insert school settings" ON public.school_settings;
DROP POLICY IF EXISTS "Public can update school settings" ON public.school_settings;
DROP POLICY IF EXISTS settings_school_manage ON public.school_settings;
DROP POLICY IF EXISTS settings_school_admin_manage ON public.school_settings;

CREATE POLICY settings_school_admin_manage ON public.school_settings
FOR ALL TO authenticated
USING (public.can_manage_school_settings(school_id))
WITH CHECK (public.can_manage_school_settings(school_id));
