BEGIN;

SELECT plan(8);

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

INSERT INTO public.school_settings (school_id, school_name)
VALUES
  ('00000000-0000-0000-0000-000000000101', 'Settings RLS A'),
  ('00000000-0000-0000-0000-000000000102', 'Settings RLS B'),
  ('00000000-0000-0000-0000-000000000103', 'Settings RLS C');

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
SELECT is(
  (SELECT count(*) FROM public.school_settings),
  2::bigint,
  'admins can read settings for every assigned school only'
);

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000202', true);
SELECT ok(
  NOT public.can_manage_school_settings('00000000-0000-0000-0000-000000000101'),
  'teachers cannot manage school settings'
);
SELECT is(
  (SELECT count(*) FROM public.school_settings),
  1::bigint,
  'teachers can read their own school settings only'
);
SELECT ok(
  public.can_read_school_settings('00000000-0000-0000-0000-000000000101'),
  'teachers can read settings for their assigned school'
);
SELECT ok(
  NOT public.can_read_school_settings('00000000-0000-0000-0000-000000000102'),
  'teachers cannot read another school''s settings'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
