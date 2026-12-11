BEGIN;

SELECT plan(4);

INSERT INTO public.schools (id, name, school_code)
VALUES
  ('00000000-0000-0000-0000-000000000101', 'Settings RLS A', 'settings-rls-a'),
  ('00000000-0000-0000-0000-000000000102', 'Settings RLS B', 'settings-rls-b'),
  ('00000000-0000-0000-0000-000000000103', 'Settings RLS C', 'settings-rls-c');

INSERT INTO public.user_roles (user_id, role, school_id)
VALUES
  ('00000000-0000-0000-0000-000000000201', 'admin', '00000000-0000-0000-0000-000000000101'),
  ('00000000-0000-0000-0000-000000000201', 'admin', '00000000-0000-0000-0000-000000000102'),
  ('00000000-0000-0000-0000-000000000202', 'teacher', '00000000-0000-0000-0000-000000000101');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000201', true);
SET LOCAL ROLE authenticated;

SELECT ok(
  public.can_manage_school_settings('00000000-0000-0000-0000-000000000101'),
  'school admins can manage their school settings'
);
SELECT ok(
  public.can_manage_school_settings('00000000-0000-0000-0000-000000000102'),
  'school admins with multiple school assignments can manage each assigned school'
);
SELECT ok(
  NOT public.can_manage_school_settings('00000000-0000-0000-0000-000000000103'),
  'school admins cannot manage another school''s settings'
);

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000202', true);
SELECT ok(
  NOT public.can_manage_school_settings('00000000-0000-0000-0000-000000000101'),
  'teachers cannot manage school settings'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
