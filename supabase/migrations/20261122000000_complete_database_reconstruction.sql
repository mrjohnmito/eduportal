BEGIN;

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'app_role' AND typnamespace = 'public'::regnamespace) THEN
    CREATE TYPE public.app_role AS ENUM ('admin', 'teacher', 'super_admin', 'accountant');
  ELSE
    ALTER TYPE public.app_role ADD VALUE IF NOT EXISTS 'super_admin';
    ALTER TYPE public.app_role ADD VALUE IF NOT EXISTS 'accountant';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.update_updated_at_column()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;

CREATE TABLE public.schools (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  logo_url text,
  school_code text NOT NULL UNIQUE,
  subscription_status boolean NOT NULL DEFAULT true,
  subscription_expiry date,
  theme_color text DEFAULT '#3B82F6',
  is_locked boolean NOT NULL DEFAULT false,
  school_level text NOT NULL DEFAULT 'jhs',
  activated_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.school_credentials (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL UNIQUE REFERENCES public.schools(id) ON DELETE CASCADE,
  admin_email text,
  admin_password_hash text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.user_roles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  role public.app_role NOT NULL,
  school_id uuid REFERENCES public.schools(id) ON DELETE CASCADE,
  UNIQUE (user_id, role, school_id)
);

CREATE TABLE public.students (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  name text NOT NULL,
  class_level text NOT NULL,
  photo_url text,
  index_number text,
  attendance_days integer NOT NULL DEFAULT 0 CHECK (attendance_days >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, index_number)
);

CREATE TABLE public.teachers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  auth_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  name text NOT NULL,
  access_code text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, access_code)
);

CREATE TABLE public.classes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  name text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, name)
);

CREATE TABLE public.teacher_class_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  teacher_id uuid NOT NULL REFERENCES public.teachers(id) ON DELETE CASCADE,
  class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, teacher_id, class_id)
);

CREATE TABLE public.scores (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  class_level text NOT NULL,
  subject text NOT NULL,
  test1 numeric(8,2) NOT NULL DEFAULT 0,
  group_work numeric(8,2) NOT NULL DEFAULT 0,
  test2 numeric(8,2) NOT NULL DEFAULT 0,
  project numeric(8,2) NOT NULL DEFAULT 0,
  exam numeric(8,2) NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, student_id, class_level, subject)
);

CREATE TABLE public.school_settings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL UNIQUE REFERENCES public.schools(id) ON DELETE CASCADE,
  school_name text NOT NULL DEFAULT 'School',
  logo_url text,
  academic_year text,
  term text,
  email text,
  phone1 text,
  phone2 text,
  motto text,
  total_school_days integer NOT NULL DEFAULT 64,
  interest_options text[] DEFAULT ARRAY['Excellent','Very Good','Good','Satisfactory','Fair'],
  conduct_options text[] DEFAULT ARRAY['Excellent','Very Good','Good','Satisfactory','Fair'],
  final_class text,
  next_term_begins text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.class_teacher_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  teacher_id uuid NOT NULL REFERENCES public.teachers(id) ON DELETE CASCADE,
  term text NOT NULL,
  academic_year text NOT NULL,
  attendance integer NOT NULL DEFAULT 0,
  interest text,
  conduct text,
  class_teacher_remark text,
  promoted_to text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, student_id, term, academic_year)
);

CREATE TABLE public.level_subjects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_level text NOT NULL,
  level text NOT NULL,
  subject text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_level, level, subject)
);

CREATE TABLE public.student_enrollments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  academic_year text NOT NULL,
  class_level text NOT NULL,
  status text NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, student_id, academic_year)
);

CREATE TABLE public.student_promotions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  student_name text NOT NULL,
  action text NOT NULL,
  from_academic_year text NOT NULL,
  from_class text NOT NULL,
  to_academic_year text,
  to_class text,
  performed_by text,
  performed_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX idx_student_promotions_no_duplicate
  ON public.student_promotions (school_id, student_id, to_academic_year)
  WHERE action IN ('promote', 'repeat');

CREATE TABLE public.admin_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  subject text NOT NULL,
  message text NOT NULL,
  is_read boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.super_admin_contact (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text,
  email text,
  whatsapp text,
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Canonical finance contract (account_id based)
CREATE TABLE public.fee_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  name text NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, name)
);

CREATE TABLE public.fee_structures (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  academic_year text NOT NULL,
  term text NOT NULL,
  class_level text NOT NULL,
  title text,
  notes text,
  total_amount numeric(12,2) NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, academic_year, term, class_level)
);

CREATE TABLE public.fee_structure_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  structure_id uuid NOT NULL REFERENCES public.fee_structures(id) ON DELETE CASCADE,
  fee_type_id uuid REFERENCES public.fee_types(id) ON DELETE SET NULL,
  fee_type_name text NOT NULL,
  fee_type text,
  amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (amount >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (structure_id, fee_type_name)
);

CREATE TABLE public.student_fee_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  academic_year text NOT NULL,
  term text NOT NULL,
  class_level text NOT NULL,
  structure_id uuid REFERENCES public.fee_structures(id) ON DELETE SET NULL,
  total_charged numeric(12,2) NOT NULL DEFAULT 0,
  total_discount numeric(12,2) NOT NULL DEFAULT 0,
  discount_amount numeric(12,2) NOT NULL DEFAULT 0,
  total_paid numeric(12,2) NOT NULL DEFAULT 0,
  amount_due numeric(12,2) GENERATED ALWAYS AS (GREATEST(total_charged - total_discount, 0)) STORED,
  total_due numeric(12,2) GENERATED ALWAYS AS (GREATEST(total_charged - total_discount, 0)) STORED,
  balance numeric(12,2) GENERATED ALWAYS AS (GREATEST(total_charged - total_discount - total_paid, 0)) STORED,
  outstanding_balance numeric(12,2) GENERATED ALWAYS AS (GREATEST(total_charged - total_discount - total_paid, 0)) STORED,
  status text GENERATED ALWAYS AS (
    CASE WHEN total_paid > (total_charged - total_discount) THEN 'OVERPAID'
         WHEN total_paid >= GREATEST(total_charged - total_discount, 0) AND GREATEST(total_charged - total_discount, 0) = 0 THEN 'PAID'
         WHEN total_paid = 0 THEN 'UNPAID'
         WHEN total_paid >= (total_charged - total_discount) THEN 'PAID'
         ELSE 'PARTIALLY PAID' END
  ) STORED,
  payment_status text GENERATED ALWAYS AS (
    CASE WHEN total_paid > (total_charged - total_discount) THEN 'OVERPAID'
         WHEN total_paid >= GREATEST(total_charged - total_discount, 0) AND GREATEST(total_charged - total_discount, 0) = 0 THEN 'PAID'
         WHEN total_paid = 0 THEN 'UNPAID'
         WHEN total_paid >= (total_charged - total_discount) THEN 'PAID'
         ELSE 'PARTIALLY PAID' END
  ) STORED,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, student_id, academic_year, term)
);

CREATE TABLE public.student_fee_charges (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES public.student_fee_accounts(id) ON DELETE CASCADE,
  fee_type_name text NOT NULL,
  amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (amount >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (account_id, fee_type_name)
);

CREATE TABLE public.fee_discounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES public.student_fee_accounts(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  original_amount numeric(12,2) NOT NULL DEFAULT 0,
  discount_amount numeric(12,2) NOT NULL CHECK (discount_amount >= 0),
  reason text,
  authorized_by text,
  authorized_by_user uuid,
  voided_at timestamptz,
  void_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.fee_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES public.student_fee_accounts(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  academic_year text NOT NULL,
  term text NOT NULL,
  fee_type text NOT NULL DEFAULT 'Tuition',
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  payment_date date NOT NULL DEFAULT CURRENT_DATE,
  payment_method text NOT NULL CHECK (payment_method IN ('Cash','Mobile Money','Bank','Other')),
  reference_number text,
  received_by text,
  received_by_user uuid,
  remarks text,
  balance_before numeric(12,2),
  balance_after numeric(12,2),
  created_by uuid,
  is_voided boolean NOT NULL DEFAULT false,
  voided_at timestamptz,
  void_reason text,
  voided_by text,
  voided_by_user uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.feeding_fee_settings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  academic_year text NOT NULL,
  term text NOT NULL,
  class_level text NOT NULL,
  daily_rate numeric(12,2) NOT NULL DEFAULT 0 CHECK (daily_rate >= 0),
  feeding_days integer NOT NULL DEFAULT 0 CHECK (feeding_days >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, academic_year, term, class_level)
);

CREATE TABLE public.student_feeding_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  academic_year text NOT NULL,
  term text NOT NULL,
  class_level text NOT NULL,
  daily_rate numeric(12,2) NOT NULL DEFAULT 0,
  feeding_days integer NOT NULL DEFAULT 0,
  is_excluded boolean NOT NULL DEFAULT false,
  excluded boolean NOT NULL DEFAULT false,
  total_charged numeric(12,2) GENERATED ALWAYS AS (CASE WHEN is_excluded OR excluded THEN 0 ELSE daily_rate * feeding_days END) STORED,
  total_paid numeric(12,2) NOT NULL DEFAULT 0,
  balance numeric(12,2) GENERATED ALWAYS AS (GREATEST((CASE WHEN is_excluded OR excluded THEN 0 ELSE daily_rate * feeding_days END) - total_paid, 0)) STORED,
  outstanding_balance numeric(12,2) GENERATED ALWAYS AS (GREATEST((CASE WHEN is_excluded OR excluded THEN 0 ELSE daily_rate * feeding_days END) - total_paid, 0)) STORED,
  status text GENERATED ALWAYS AS (
    CASE WHEN total_paid > (CASE WHEN is_excluded OR excluded THEN 0 ELSE daily_rate * feeding_days END) THEN 'OVERPAID'
         WHEN total_paid = 0 THEN 'UNPAID'
         WHEN total_paid >= (CASE WHEN is_excluded OR excluded THEN 0 ELSE daily_rate * feeding_days END) THEN 'PAID'
         ELSE 'PARTIALLY PAID' END
  ) STORED,
  payment_status text GENERATED ALWAYS AS (
    CASE WHEN total_paid > (CASE WHEN is_excluded OR excluded THEN 0 ELSE daily_rate * feeding_days END) THEN 'OVERPAID'
         WHEN total_paid = 0 THEN 'UNPAID'
         WHEN total_paid >= (CASE WHEN is_excluded OR excluded THEN 0 ELSE daily_rate * feeding_days END) THEN 'PAID'
         ELSE 'PARTIALLY PAID' END
  ) STORED,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, student_id, academic_year, term)
);

CREATE TABLE public.feeding_fee_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES public.student_feeding_accounts(id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  academic_year text NOT NULL,
  term text NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  payment_date date NOT NULL DEFAULT CURRENT_DATE,
  payment_method text NOT NULL CHECK (payment_method IN ('Cash','Mobile Money','Bank','Other')),
  reference_number text,
  received_by text,
  received_by_user uuid,
  remarks text,
  balance_before numeric(12,2),
  balance_after numeric(12,2),
  created_by uuid,
  is_voided boolean NOT NULL DEFAULT false,
  voided_at timestamptz,
  void_reason text,
  voided_by text,
  voided_by_user uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE SEQUENCE public.fee_receipt_seq START 1000;

CREATE TABLE public.fee_receipts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid NOT NULL REFERENCES public.schools(id) ON DELETE CASCADE,
  receipt_number text NOT NULL UNIQUE,
  payment_kind text NOT NULL CHECK (payment_kind IN ('school','feeding')),
  payment_id uuid NOT NULL,
  student_id uuid NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  academic_year text NOT NULL,
  term text NOT NULL,
  class_level text,
  amount numeric(12,2) NOT NULL,
  balance_before numeric(12,2),
  balance_after numeric(12,2),
  payment_method text,
  reference_number text,
  received_by text,
  issued_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (payment_kind, payment_id)
);

CREATE TABLE public.fee_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id uuid REFERENCES public.schools(id) ON DELETE CASCADE,
  actor_id uuid,
  action text NOT NULL,
  entity_type text NOT NULL,
  entity_id uuid,
  before_data jsonb,
  after_data jsonb,
  details jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Security helpers
CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role public.app_role)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id AND role = _role
  );
$$;

CREATE OR REPLACE FUNCTION public.get_user_school_id(_user_id uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT school_id FROM public.user_roles
  WHERE user_id = _user_id
  ORDER BY CASE role WHEN 'super_admin' THEN 0 ELSE 1 END
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.user_in_school(_user_id uuid, _school_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT public.has_role(_user_id, 'super_admin'::public.app_role)
      OR public.get_user_school_id(_user_id) = _school_id;
$$;

CREATE OR REPLACE FUNCTION public.has_finance_access(_user_id uuid, _school_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT public.has_role(_user_id, 'super_admin'::public.app_role)
      OR (_school_id = public.get_user_school_id(_user_id)
          AND (public.has_role(_user_id, 'admin'::public.app_role)
            OR public.has_role(_user_id, 'accountant'::public.app_role)));
$$;

CREATE OR REPLACE FUNCTION public.can_configure_finance(_user_id uuid, _school_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT public.has_role(_user_id, 'super_admin'::public.app_role)
      OR (_school_id = public.get_user_school_id(_user_id)
          AND public.has_role(_user_id, 'admin'::public.app_role));
$$;

CREATE OR REPLACE FUNCTION public.can_manage_student_class(_school_id uuid, _class_level text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT public.user_in_school(auth.uid(), _school_id)
     AND (public.has_role(auth.uid(), 'admin'::public.app_role)
       OR public.has_role(auth.uid(), 'teacher'::public.app_role)
       OR public.has_role(auth.uid(), 'super_admin'::public.app_role));
$$;

CREATE OR REPLACE FUNCTION public.can_access_student_class(_school_id uuid, _class_level text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT public.user_in_school(auth.uid(), _school_id);
$$;

-- Referential integrity across school boundaries
CREATE OR REPLACE FUNCTION public.validate_student_school()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.students s
                 WHERE s.id = NEW.student_id AND s.school_id = NEW.school_id) THEN
    RAISE EXCEPTION 'Student does not belong to the row school';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.validate_assignment_school()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.teachers t
                 WHERE t.id = NEW.teacher_id AND t.school_id = NEW.school_id)
     OR NOT EXISTS (SELECT 1 FROM public.classes c
                    WHERE c.id = NEW.class_id AND c.school_id = NEW.school_id) THEN
    RAISE EXCEPTION 'Teacher and class must belong to the assignment school';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER validate_assignment_school_trigger
BEFORE INSERT OR UPDATE ON public.teacher_class_assignments
FOR EACH ROW EXECUTE FUNCTION public.validate_assignment_school();

CREATE TRIGGER validate_score_student_school
BEFORE INSERT OR UPDATE ON public.scores
FOR EACH ROW EXECUTE FUNCTION public.validate_student_school();

CREATE TRIGGER validate_report_student_school
BEFORE INSERT OR UPDATE ON public.class_teacher_reports
FOR EACH ROW EXECUTE FUNCTION public.validate_student_school();

CREATE TRIGGER validate_enrollment_student_school
BEFORE INSERT OR UPDATE ON public.student_enrollments
FOR EACH ROW EXECUTE FUNCTION public.validate_student_school();

CREATE TRIGGER validate_promotion_student_school
BEFORE INSERT OR UPDATE ON public.student_promotions
FOR EACH ROW EXECUTE FUNCTION public.validate_student_school();

CREATE OR REPLACE FUNCTION public.validate_fee_relationships()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF TG_TABLE_NAME = 'student_fee_charges' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.student_fee_accounts a
      WHERE a.id=NEW.account_id AND a.school_id=NEW.school_id
    ) THEN RAISE EXCEPTION 'Fee charge account is outside the row school'; END IF;
  ELSIF TG_TABLE_NAME = 'fee_discounts' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.student_fee_accounts a
      WHERE a.id=NEW.account_id AND a.school_id=NEW.school_id
        AND a.student_id=NEW.student_id
    ) THEN RAISE EXCEPTION 'Discount account is outside the row school or student'; END IF;
  ELSIF TG_TABLE_NAME = 'fee_payments' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.student_fee_accounts a
      WHERE a.id=NEW.account_id AND a.school_id=NEW.school_id
        AND a.student_id=NEW.student_id
    ) THEN RAISE EXCEPTION 'Fee payment account is outside the row school or student'; END IF;
  ELSIF TG_TABLE_NAME = 'student_feeding_accounts' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.students s
      WHERE s.id=NEW.student_id AND s.school_id=NEW.school_id
    ) THEN RAISE EXCEPTION 'Feeding account student is outside the row school'; END IF;
  ELSIF TG_TABLE_NAME = 'feeding_fee_payments' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.student_feeding_accounts a
      WHERE a.id=NEW.account_id AND a.school_id=NEW.school_id
        AND a.student_id=NEW.student_id
    ) THEN RAISE EXCEPTION 'Feeding payment account is outside the row school or student'; END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER validate_fee_charge_relationship
BEFORE INSERT OR UPDATE ON public.student_fee_charges
FOR EACH ROW EXECUTE FUNCTION public.validate_fee_relationships();

CREATE TRIGGER validate_fee_discount_relationship
BEFORE INSERT OR UPDATE ON public.fee_discounts
FOR EACH ROW EXECUTE FUNCTION public.validate_fee_relationships();

CREATE TRIGGER validate_fee_payment_relationship
BEFORE INSERT OR UPDATE ON public.fee_payments
FOR EACH ROW EXECUTE FUNCTION public.validate_fee_relationships();

CREATE TRIGGER validate_feeding_account_relationship
BEFORE INSERT OR UPDATE ON public.student_feeding_accounts
FOR EACH ROW EXECUTE FUNCTION public.validate_fee_relationships();

CREATE TRIGGER validate_feeding_payment_relationship
BEFORE INSERT OR UPDATE ON public.feeding_fee_payments
FOR EACH ROW EXECUTE FUNCTION public.validate_fee_relationships();

-- Updated-at triggers
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'school_credentials','students','teachers','scores','school_settings',
    'class_teacher_reports','student_enrollments','fee_types','fee_structures',
    'fee_structure_items','student_fee_accounts','student_fee_charges',
    'fee_discounts','fee_payments','feeding_fee_settings',
    'student_feeding_accounts','feeding_fee_payments'
  ] LOOP
    EXECUTE format(
      'DROP TRIGGER IF EXISTS update_%I_updated_at ON public.%I;
       CREATE TRIGGER update_%I_updated_at BEFORE UPDATE ON public.%I
       FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();',
      t,t,t,t
    );
  END LOOP;
END $$;

-- Finance recalculation
CREATE OR REPLACE FUNCTION public.recalc_fee_account(_account_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  UPDATE public.student_fee_accounts a
  SET total_charged = COALESCE((SELECT SUM(c.amount) FROM public.student_fee_charges c WHERE c.account_id = a.id),0),
      total_discount = COALESCE((SELECT SUM(d.discount_amount) FROM public.fee_discounts d
                                 WHERE d.account_id = a.id AND d.voided_at IS NULL),0),
      discount_amount = COALESCE((SELECT SUM(d.discount_amount) FROM public.fee_discounts d
                                  WHERE d.account_id = a.id AND d.voided_at IS NULL),0),
      total_paid = COALESCE((SELECT SUM(p.amount) FROM public.fee_payments p
                             WHERE p.account_id = a.id AND NOT p.is_voided),0),
      updated_at = now()
  WHERE a.id = _account_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_recalc_fee_account()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE aid uuid;
BEGIN
  aid := CASE WHEN TG_OP = 'DELETE' THEN OLD.account_id ELSE NEW.account_id END;
  PERFORM public.recalc_fee_account(aid);
  IF TG_OP = 'UPDATE' AND OLD.account_id IS DISTINCT FROM NEW.account_id THEN
    PERFORM public.recalc_fee_account(OLD.account_id);
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;

CREATE TRIGGER trg_charges_recalc AFTER INSERT OR UPDATE OR DELETE ON public.student_fee_charges
FOR EACH ROW EXECUTE FUNCTION public.trg_recalc_fee_account();
CREATE TRIGGER trg_payments_recalc AFTER INSERT OR UPDATE OR DELETE ON public.fee_payments
FOR EACH ROW EXECUTE FUNCTION public.trg_recalc_fee_account();
CREATE TRIGGER trg_discounts_recalc AFTER INSERT OR UPDATE OR DELETE ON public.fee_discounts
FOR EACH ROW EXECUTE FUNCTION public.trg_recalc_fee_account();

CREATE OR REPLACE FUNCTION public.trg_recalc_feeding_account()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE aid uuid;
BEGIN
  aid := CASE WHEN TG_OP = 'DELETE' THEN OLD.account_id ELSE NEW.account_id END;
  UPDATE public.student_feeding_accounts a
  SET total_paid = COALESCE((SELECT SUM(p.amount) FROM public.feeding_fee_payments p
                             WHERE p.account_id = a.id AND NOT p.is_voided),0),
      updated_at = now()
  WHERE a.id = aid;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;

CREATE TRIGGER trg_feeding_payments_recalc AFTER INSERT OR UPDATE OR DELETE ON public.feeding_fee_payments
FOR EACH ROW EXECUTE FUNCTION public.trg_recalc_feeding_account();

CREATE OR REPLACE FUNCTION public.trg_fee_audit()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE sid uuid; eid uuid;
BEGIN
  IF TG_OP = 'DELETE' THEN sid := OLD.school_id; eid := OLD.id;
  ELSE sid := NEW.school_id; eid := NEW.id;
  END IF;
  INSERT INTO public.fee_audit_logs
    (school_id, actor_id, action, entity_type, entity_id, before_data, after_data)
  VALUES (sid, auth.uid(), TG_OP, TG_TABLE_NAME, eid,
          CASE WHEN TG_OP = 'INSERT' THEN NULL ELSE to_jsonb(OLD) END,
          CASE WHEN TG_OP = 'DELETE' THEN NULL ELSE to_jsonb(NEW) END);
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;

CREATE TRIGGER trg_audit_fee_structures AFTER INSERT OR UPDATE OR DELETE ON public.fee_structures
FOR EACH ROW EXECUTE FUNCTION public.trg_fee_audit();
CREATE TRIGGER trg_audit_fee_payments AFTER INSERT OR UPDATE OR DELETE ON public.fee_payments
FOR EACH ROW EXECUTE FUNCTION public.trg_fee_audit();
CREATE TRIGGER trg_audit_feeding_payments AFTER INSERT OR UPDATE OR DELETE ON public.feeding_fee_payments
FOR EACH ROW EXECUTE FUNCTION public.trg_fee_audit();
CREATE TRIGGER trg_audit_discounts AFTER INSERT OR UPDATE OR DELETE ON public.fee_discounts
FOR EACH ROW EXECUTE FUNCTION public.trg_fee_audit();
CREATE TRIGGER trg_audit_charges AFTER INSERT OR UPDATE OR DELETE ON public.student_fee_charges
FOR EACH ROW EXECUTE FUNCTION public.trg_fee_audit();

-- School-row authorization
ALTER TABLE public.schools ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.school_credentials ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.students ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teachers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_class_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.school_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.class_teacher_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.level_subjects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_enrollments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_promotions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.super_admin_contact ENABLE ROW LEVEL SECURITY;

CREATE POLICY schools_public_read ON public.schools FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY schools_super_admin_insert ON public.schools FOR INSERT TO authenticated
WITH CHECK (public.has_role(auth.uid(), 'super_admin'::public.app_role));
CREATE POLICY schools_super_admin_update ON public.schools FOR UPDATE TO authenticated
USING (public.has_role(auth.uid(), 'super_admin'::public.app_role))
WITH CHECK (public.has_role(auth.uid(), 'super_admin'::public.app_role));
CREATE POLICY schools_super_admin_delete ON public.schools FOR DELETE TO authenticated
USING (public.has_role(auth.uid(), 'super_admin'::public.app_role));

CREATE POLICY school_credentials_super_admin ON public.school_credentials FOR ALL TO authenticated
USING (public.has_role(auth.uid(), 'super_admin'::public.app_role))
WITH CHECK (public.has_role(auth.uid(), 'super_admin'::public.app_role));

CREATE POLICY user_roles_super_admin ON public.user_roles FOR ALL TO authenticated
USING (public.has_role(auth.uid(), 'super_admin'::public.app_role))
WITH CHECK (public.has_role(auth.uid(), 'super_admin'::public.app_role));
CREATE POLICY user_roles_self_read ON public.user_roles FOR SELECT TO authenticated
USING (user_id = auth.uid());

CREATE POLICY students_school_read ON public.students FOR SELECT TO authenticated
USING (public.user_in_school(auth.uid(), school_id));
CREATE POLICY students_school_insert ON public.students FOR INSERT TO authenticated
WITH CHECK (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)));
CREATE POLICY students_school_update ON public.students FOR UPDATE TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)))
WITH CHECK (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)));
CREATE POLICY students_school_delete ON public.students FOR DELETE TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)));

CREATE POLICY teachers_school_read ON public.teachers FOR SELECT TO authenticated
USING (public.user_in_school(auth.uid(), school_id));
CREATE POLICY teachers_school_manage ON public.teachers FOR ALL TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)))
WITH CHECK (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)));

CREATE POLICY classes_school_read ON public.classes FOR SELECT TO authenticated
USING (public.user_in_school(auth.uid(), school_id));
CREATE POLICY classes_school_manage ON public.classes FOR ALL TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)))
WITH CHECK (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)));

CREATE POLICY assignments_school_read ON public.teacher_class_assignments FOR SELECT TO authenticated
USING (public.user_in_school(auth.uid(), school_id));
CREATE POLICY assignments_school_manage ON public.teacher_class_assignments FOR ALL TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)))
WITH CHECK (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)));

CREATE POLICY scores_school_read ON public.scores FOR SELECT TO authenticated
USING (public.user_in_school(auth.uid(), school_id));
CREATE POLICY scores_school_manage ON public.scores FOR ALL TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'teacher'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)))
WITH CHECK (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'teacher'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)));

CREATE POLICY settings_public_read ON public.school_settings FOR SELECT TO anon, authenticated
USING (true);
CREATE POLICY settings_school_manage ON public.school_settings FOR ALL TO authenticated
USING (public.user_in_school(auth.uid(), school_id))
WITH CHECK (public.user_in_school(auth.uid(), school_id));

CREATE POLICY reports_school_read ON public.class_teacher_reports FOR SELECT TO authenticated
USING (public.user_in_school(auth.uid(), school_id));
CREATE POLICY reports_school_manage ON public.class_teacher_reports FOR ALL TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'teacher'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)))
WITH CHECK (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'teacher'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)));

CREATE POLICY level_subjects_public_read ON public.level_subjects FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY level_subjects_super_admin_manage ON public.level_subjects FOR ALL TO authenticated
USING (public.has_role(auth.uid(), 'super_admin'::public.app_role))
WITH CHECK (public.has_role(auth.uid(), 'super_admin'::public.app_role));

CREATE POLICY enrollments_school_read ON public.student_enrollments FOR SELECT TO authenticated
USING (public.user_in_school(auth.uid(), school_id));
CREATE POLICY enrollments_school_manage ON public.student_enrollments FOR ALL TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)))
WITH CHECK (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)));

CREATE POLICY promotions_school_read ON public.student_promotions FOR SELECT TO authenticated
USING (public.user_in_school(auth.uid(), school_id));
CREATE POLICY promotions_school_manage ON public.student_promotions FOR ALL TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)))
WITH CHECK (public.user_in_school(auth.uid(), school_id)
       AND (public.has_role(auth.uid(), 'admin'::public.app_role)
         OR public.has_role(auth.uid(), 'super_admin'::public.app_role)));

CREATE POLICY admin_messages_read ON public.admin_messages FOR SELECT TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       OR public.has_role(auth.uid(), 'super_admin'::public.app_role));
CREATE POLICY admin_messages_admin_manage ON public.admin_messages FOR ALL TO authenticated
USING (public.user_in_school(auth.uid(), school_id)
       OR public.has_role(auth.uid(), 'super_admin'::public.app_role))
WITH CHECK (public.user_in_school(auth.uid(), school_id)
       OR public.has_role(auth.uid(), 'super_admin'::public.app_role));

CREATE POLICY super_admin_contact_read ON public.super_admin_contact FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY super_admin_contact_manage ON public.super_admin_contact FOR ALL TO authenticated
USING (public.has_role(auth.uid(), 'super_admin'::public.app_role))
WITH CHECK (public.has_role(auth.uid(), 'super_admin'::public.app_role));

-- Finance RLS
ALTER TABLE public.fee_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_structures ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_structure_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_fee_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_fee_charges ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_discounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.feeding_fee_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_feeding_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.feeding_fee_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_audit_logs ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'fee_types','fee_structures','fee_structure_items','student_fee_accounts',
    'student_fee_charges','fee_discounts','fee_payments','feeding_fee_settings',
    'student_feeding_accounts','feeding_fee_payments','fee_receipts','fee_audit_logs'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

-- Finance read: admin/accountant in school, super admin global
CREATE POLICY fee_types_read ON public.fee_types FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY fee_types_manage ON public.fee_types FOR ALL TO authenticated
USING (public.can_configure_finance(auth.uid(), school_id))
WITH CHECK (public.can_configure_finance(auth.uid(), school_id));

CREATE POLICY fee_structures_read ON public.fee_structures FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY fee_structures_manage ON public.fee_structures FOR ALL TO authenticated
USING (public.can_configure_finance(auth.uid(), school_id))
WITH CHECK (public.can_configure_finance(auth.uid(), school_id));

CREATE POLICY fee_structure_items_read ON public.fee_structure_items FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY fee_structure_items_manage ON public.fee_structure_items FOR ALL TO authenticated
USING (public.can_configure_finance(auth.uid(), school_id))
WITH CHECK (public.can_configure_finance(auth.uid(), school_id));

CREATE POLICY student_fee_accounts_read ON public.student_fee_accounts FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY student_fee_accounts_manage ON public.student_fee_accounts FOR ALL TO authenticated
USING (public.has_finance_access(auth.uid(), school_id))
WITH CHECK (public.has_finance_access(auth.uid(), school_id));

CREATE POLICY student_fee_charges_read ON public.student_fee_charges FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY student_fee_charges_manage ON public.student_fee_charges FOR ALL TO authenticated
USING (public.can_configure_finance(auth.uid(), school_id))
WITH CHECK (public.can_configure_finance(auth.uid(), school_id));

CREATE POLICY fee_discounts_read ON public.fee_discounts FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY fee_discounts_manage ON public.fee_discounts FOR ALL TO authenticated
USING (public.can_configure_finance(auth.uid(), school_id))
WITH CHECK (public.can_configure_finance(auth.uid(), school_id));

CREATE POLICY fee_payments_read ON public.fee_payments FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY fee_payments_manage ON public.fee_payments FOR ALL TO authenticated
USING (public.has_finance_access(auth.uid(), school_id))
WITH CHECK (public.has_finance_access(auth.uid(), school_id));

CREATE POLICY feeding_settings_read ON public.feeding_fee_settings FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY feeding_settings_manage ON public.feeding_fee_settings FOR ALL TO authenticated
USING (public.can_configure_finance(auth.uid(), school_id))
WITH CHECK (public.can_configure_finance(auth.uid(), school_id));

CREATE POLICY feeding_accounts_read ON public.student_feeding_accounts FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY feeding_accounts_manage ON public.student_feeding_accounts FOR ALL TO authenticated
USING (public.has_finance_access(auth.uid(), school_id))
WITH CHECK (public.has_finance_access(auth.uid(), school_id));

CREATE POLICY feeding_payments_read ON public.feeding_fee_payments FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY feeding_payments_manage ON public.feeding_fee_payments FOR ALL TO authenticated
USING (public.has_finance_access(auth.uid(), school_id))
WITH CHECK (public.has_finance_access(auth.uid(), school_id));

CREATE POLICY fee_receipts_read ON public.fee_receipts FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));
CREATE POLICY fee_receipts_insert ON public.fee_receipts FOR INSERT TO authenticated
WITH CHECK (public.has_finance_access(auth.uid(), school_id));

CREATE POLICY fee_audit_read ON public.fee_audit_logs FOR SELECT TO authenticated
USING (public.has_finance_access(auth.uid(), school_id));

-- Canonical finance views, security-invoker
CREATE VIEW public.student_financial_statement WITH (security_invoker = true) AS
SELECT s.school_id, s.id AS student_id, s.name AS student_name,
       sf.academic_year, sf.term, sf.class_level,
       sf.total_charged AS school_fees_charged,
       sf.total_discount AS school_fees_discount,
       sf.total_paid AS school_fees_paid,
       sf.amount_due AS school_fees_due,
       sf.balance AS school_fees_balance,
       sf.status AS school_fees_status,
       ff.total_charged AS feeding_fees_charged,
       ff.total_paid AS feeding_fees_paid,
       ff.balance AS feeding_fees_balance,
       ff.status AS feeding_fees_status,
       ff.is_excluded AS feeding_excluded,
       COALESCE(sf.balance,0) + COALESCE(ff.balance,0) AS total_outstanding
FROM public.students s
LEFT JOIN public.student_fee_accounts sf ON sf.student_id = s.id
LEFT JOIN public.student_feeding_accounts ff
  ON ff.student_id = s.id AND ff.academic_year = sf.academic_year AND ff.term = sf.term;

CREATE VIEW public.student_arrears_report WITH (security_invoker = true) AS
SELECT * FROM public.student_financial_statement
WHERE total_outstanding > 0;

CREATE VIEW public.daily_collection_report WITH (security_invoker = true) AS
SELECT p.school_id,p.id AS payment_id,p.student_id,s.name AS student_name,s.class_level,
       p.academic_year,p.term,p.amount,p.payment_date,p.payment_method,
       p.reference_number,p.received_by,p.remarks,r.receipt_number,'School Fee'::text AS payment_type
FROM public.fee_payments p
JOIN public.students s ON s.id=p.student_id
LEFT JOIN public.fee_receipts r ON r.payment_kind='school' AND r.payment_id=p.id
WHERE NOT p.is_voided
UNION ALL
SELECT p.school_id,p.id,p.student_id,s.name,s.class_level,p.academic_year,p.term,p.amount,
       p.payment_date,p.payment_method,p.reference_number,p.received_by,p.remarks,r.receipt_number,
       'Feeding Fee'::text
FROM public.feeding_fee_payments p
JOIN public.students s ON s.id=p.student_id
LEFT JOIN public.fee_receipts r ON r.payment_kind='feeding' AND r.payment_id=p.id
WHERE NOT p.is_voided;

CREATE VIEW public.payment_method_report WITH (security_invoker = true) AS
SELECT school_id,payment_date,payment_type,payment_method,academic_year,term,
       COUNT(*) AS payment_count,SUM(amount) AS total_amount
FROM public.daily_collection_report
GROUP BY school_id,payment_date,payment_type,payment_method,academic_year,term;

CREATE VIEW public.voided_payments_detailed_report WITH (security_invoker = true) AS
SELECT p.school_id,p.id AS payment_id,p.student_id,s.name AS student_name,s.class_level,
       p.academic_year,p.term,p.amount,p.payment_date,p.payment_method,r.receipt_number,
       p.received_by,p.voided_by,p.voided_at,p.void_reason,'VOIDED'::text AS status,
       'School Fee'::text AS payment_type
FROM public.fee_payments p
JOIN public.students s ON s.id=p.student_id
LEFT JOIN public.fee_receipts r ON r.payment_kind='school' AND r.payment_id=p.id
WHERE p.is_voided
UNION ALL
SELECT p.school_id,p.id,p.student_id,s.name,s.class_level,p.academic_year,p.term,p.amount,
       p.payment_date,p.payment_method,r.receipt_number,p.received_by,p.voided_by,p.voided_at,
       p.void_reason,'VOIDED'::text,'Feeding Fee'::text
FROM public.feeding_fee_payments p
JOIN public.students s ON s.id=p.student_id
LEFT JOIN public.fee_receipts r ON r.payment_kind='feeding' AND r.payment_id=p.id
WHERE p.is_voided;

CREATE VIEW public.financial_dashboard WITH (security_invoker = true) AS
WITH keys AS (
  SELECT school_id,academic_year,term FROM public.student_fee_accounts
  UNION
  SELECT school_id,academic_year,term FROM public.student_feeding_accounts
),
sf AS (
  SELECT school_id,academic_year,term,
         SUM(total_charged) total_charged,SUM(total_paid) collected,SUM(balance) outstanding
  FROM public.student_fee_accounts GROUP BY school_id,academic_year,term
),
ff AS (
  SELECT school_id,academic_year,term,
         SUM(total_charged) total_charged,SUM(total_paid) collected,SUM(balance) outstanding
  FROM public.student_feeding_accounts GROUP BY school_id,academic_year,term
),
today AS (
  SELECT school_id,academic_year,term,
         SUM(amount) FILTER (WHERE payment_date=CURRENT_DATE) school_today
  FROM public.fee_payments WHERE NOT is_voided GROUP BY school_id,academic_year,term
),
todayf AS (
  SELECT school_id,academic_year,term,
         SUM(amount) FILTER (WHERE payment_date=CURRENT_DATE) feeding_today
  FROM public.feeding_fee_payments WHERE NOT is_voided GROUP BY school_id,academic_year,term
),
arrears AS (
  SELECT school_id,academic_year,term,COUNT(*) students_with_arrears
  FROM public.student_arrears_report GROUP BY school_id,academic_year,term
),
voids AS (
  SELECT school_id,academic_year,term,
         COUNT(*) voided_payment_count,SUM(amount) voided_payment_amount
  FROM public.voided_payments_detailed_report GROUP BY school_id,academic_year,term
)
SELECT k.school_id,k.academic_year,k.term,
       COALESCE(sf.total_charged,0) total_school_fees_charged,
       COALESCE(sf.collected,0) total_school_fees_collected,
       COALESCE(sf.outstanding,0) outstanding_school_fees,
       COALESCE(ff.total_charged,0) total_feeding_fees_charged,
       COALESCE(ff.collected,0) total_feeding_fees_collected,
       COALESCE(ff.outstanding,0) outstanding_feeding_fees,
       COALESCE(sf.total_charged,0)+COALESCE(ff.total_charged,0) total_charged,
       COALESCE(sf.collected,0)+COALESCE(ff.collected,0) total_collected,
       COALESCE(sf.outstanding,0)+COALESCE(ff.outstanding,0) total_outstanding,
       COALESCE(a.students_with_arrears,0) students_with_arrears,
       COALESCE(t.school_today,0) today_school_fees_collected,
       COALESCE(tf.feeding_today,0) today_feeding_fees_collected,
       COALESCE(t.school_today,0)+COALESCE(tf.feeding_today,0) today_total_collected,
       COALESCE(v.voided_payment_count,0) voided_payment_count,
       COALESCE(v.voided_payment_amount,0) voided_payment_amount
FROM keys k
LEFT JOIN sf ON sf.school_id=k.school_id AND sf.academic_year=k.academic_year AND sf.term=k.term
LEFT JOIN ff ON ff.school_id=k.school_id AND ff.academic_year=k.academic_year AND ff.term=k.term
LEFT JOIN today t ON t.school_id=k.school_id AND t.academic_year=k.academic_year AND t.term=k.term
LEFT JOIN todayf tf ON tf.school_id=k.school_id AND tf.academic_year=k.academic_year AND tf.term=k.term
LEFT JOIN arrears a ON a.school_id=k.school_id AND a.academic_year=k.academic_year AND a.term=k.term
LEFT JOIN voids v ON v.school_id=k.school_id AND v.academic_year=k.academic_year AND v.term=k.term;

-- Canonical finance RPC contract
CREATE OR REPLACE FUNCTION public.record_school_fee_payment(
  _account_id uuid,
  _amount numeric,
  _payment_date date,
  _payment_method text,
  _reference_number text DEFAULT NULL,
  _received_by text DEFAULT NULL,
  _remarks text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE acc public.student_fee_accounts%ROWTYPE;
        pid uuid; rn text; bb numeric; ba numeric;
BEGIN
  SELECT * INTO acc FROM public.student_fee_accounts WHERE id=_account_id;
  IF acc.id IS NULL THEN RAISE EXCEPTION 'Fee account not found'; END IF;
  IF NOT public.has_finance_access(auth.uid(), acc.school_id) THEN
    RAISE EXCEPTION 'Not authorised to record payments for this school';
  END IF;
  IF _amount IS NULL OR _amount <= 0 THEN RAISE EXCEPTION 'Amount must be greater than zero'; END IF;
  IF _payment_method NOT IN ('Cash','Mobile Money','Bank','Other') THEN RAISE EXCEPTION 'Invalid payment method'; END IF;

  bb := COALESCE(acc.balance,0);
  INSERT INTO public.fee_payments
    (school_id,account_id,student_id,academic_year,term,amount,payment_date,payment_method,
     reference_number,received_by,received_by_user,remarks,balance_before,created_by)
  VALUES
    (acc.school_id,acc.id,acc.student_id,acc.academic_year,acc.term,_amount,
     COALESCE(_payment_date,CURRENT_DATE),_payment_method,_reference_number,_received_by,
     auth.uid(),_remarks,bb,auth.uid())
  RETURNING id INTO pid;

  SELECT COALESCE(balance,0) INTO ba FROM public.student_fee_accounts WHERE id=_account_id;
  UPDATE public.fee_payments SET balance_after=ba WHERE id=pid;

  rn := 'RCP-' || lpad(nextval('public.fee_receipt_seq')::text,6,'0');
  INSERT INTO public.fee_receipts
    (school_id,receipt_number,payment_kind,payment_id,student_id,academic_year,term,class_level,
     amount,balance_before,balance_after,payment_method,reference_number,received_by)
  VALUES
    (acc.school_id,rn,'school',pid,acc.student_id,acc.academic_year,acc.term,acc.class_level,
     _amount,bb,ba,_payment_method,_reference_number,_received_by);

  RETURN jsonb_build_object('payment_id',pid,'receipt_number',rn,'balance_before',bb,'balance_after',ba);
END;
$$;

CREATE OR REPLACE FUNCTION public.record_feeding_fee_payment(
  _account_id uuid,
  _amount numeric,
  _payment_date date,
  _payment_method text,
  _reference_number text DEFAULT NULL,
  _received_by text DEFAULT NULL,
  _remarks text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE acc public.student_feeding_accounts%ROWTYPE;
        pid uuid; rn text; bb numeric; ba numeric;
BEGIN
  SELECT * INTO acc FROM public.student_feeding_accounts WHERE id=_account_id;
  IF acc.id IS NULL THEN RAISE EXCEPTION 'Feeding account not found'; END IF;
  IF NOT public.has_finance_access(auth.uid(), acc.school_id) THEN
    RAISE EXCEPTION 'Not authorised to record payments for this school';
  END IF;
  IF acc.is_excluded OR acc.excluded THEN RAISE EXCEPTION 'This student is excluded from feeding fees'; END IF;
  IF _amount IS NULL OR _amount <= 0 THEN RAISE EXCEPTION 'Amount must be greater than zero'; END IF;
  IF _payment_method NOT IN ('Cash','Mobile Money','Bank','Other') THEN RAISE EXCEPTION 'Invalid payment method'; END IF;

  bb := COALESCE(acc.balance,0);
  INSERT INTO public.feeding_fee_payments
    (school_id,account_id,student_id,academic_year,term,amount,payment_date,payment_method,
     reference_number,received_by,received_by_user,remarks,balance_before,created_by)
  VALUES
    (acc.school_id,acc.id,acc.student_id,acc.academic_year,acc.term,_amount,
     COALESCE(_payment_date,CURRENT_DATE),_payment_method,_reference_number,_received_by,
     auth.uid(),_remarks,bb,auth.uid())
  RETURNING id INTO pid;

  SELECT COALESCE(balance,0) INTO ba FROM public.student_feeding_accounts WHERE id=_account_id;
  UPDATE public.feeding_fee_payments SET balance_after=ba WHERE id=pid;

  rn := 'RCF-' || lpad(nextval('public.fee_receipt_seq')::text,6,'0');
  INSERT INTO public.fee_receipts
    (school_id,receipt_number,payment_kind,payment_id,student_id,academic_year,term,class_level,
     amount,balance_before,balance_after,payment_method,reference_number,received_by)
  VALUES
    (acc.school_id,rn,'feeding',pid,acc.student_id,acc.academic_year,acc.term,acc.class_level,
     _amount,bb,ba,_payment_method,_reference_number,_received_by);

  RETURN jsonb_build_object('payment_id',pid,'receipt_number',rn,'balance_before',bb,'balance_after',ba);
END;
$$;

-- Legacy school/student payment overload used by older clients
CREATE OR REPLACE FUNCTION public.record_school_fee_payment(
  p_school_id uuid,p_student_id uuid,p_amount numeric,p_payment_method text,
  p_reference_number text DEFAULT NULL,p_received_by text DEFAULT NULL,p_remarks text DEFAULT NULL,
  p_academic_year text DEFAULT NULL,p_term text DEFAULT NULL
) RETURNS public.fee_payments LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE acc public.student_fee_accounts%ROWTYPE;
        stu public.students%ROWTYPE;
        pay public.fee_payments%ROWTYPE;
        yr text; tm text; charged numeric;
BEGIN
  IF NOT public.has_finance_access(auth.uid(),p_school_id) THEN RAISE EXCEPTION 'Not authorised'; END IF;
  yr := COALESCE(p_academic_year,'');
  tm := COALESCE(p_term,'');
  SELECT * INTO stu FROM public.students WHERE id=p_student_id AND school_id=p_school_id;
  IF stu.id IS NULL THEN RAISE EXCEPTION 'Student does not belong to this school'; END IF;
  SELECT * INTO acc FROM public.student_fee_accounts
  WHERE school_id=p_school_id AND student_id=p_student_id AND academic_year=yr AND term=tm
  FOR UPDATE;
  IF acc.id IS NULL THEN
    SELECT COALESCE(total_amount,0) INTO charged FROM public.fee_structures
    WHERE school_id=p_school_id AND academic_year=yr AND term=tm AND class_level=stu.class_level;
    INSERT INTO public.student_fee_accounts
      (school_id,student_id,academic_year,term,class_level,total_charged)
    VALUES (p_school_id,p_student_id,yr,tm,stu.class_level,COALESCE(charged,0))
    RETURNING * INTO acc;
  END IF;
  PERFORM public.record_school_fee_payment(acc.id,p_amount,CURRENT_DATE,p_payment_method,p_reference_number,p_received_by,p_remarks);
  SELECT * INTO pay FROM public.fee_payments
  WHERE account_id=acc.id ORDER BY created_at DESC LIMIT 1;
  RETURN pay;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_feeding_fee_payment(
  p_school_id uuid,p_student_id uuid,p_amount numeric,p_payment_method text,
  p_reference_number text DEFAULT NULL,p_received_by text DEFAULT NULL,p_remarks text DEFAULT NULL,
  p_academic_year text DEFAULT NULL,p_term text DEFAULT NULL
) RETURNS public.feeding_fee_payments LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE acc public.student_feeding_accounts%ROWTYPE;
        stu public.students%ROWTYPE;
        pay public.feeding_fee_payments%ROWTYPE;
        yr text; tm text; settings public.feeding_fee_settings%ROWTYPE;
BEGIN
  IF NOT public.has_finance_access(auth.uid(),p_school_id) THEN RAISE EXCEPTION 'Not authorised'; END IF;
  yr := COALESCE(p_academic_year,'');
  tm := COALESCE(p_term,'');
  SELECT * INTO stu FROM public.students WHERE id=p_student_id AND school_id=p_school_id;
  IF stu.id IS NULL THEN RAISE EXCEPTION 'Student does not belong to this school'; END IF;
  SELECT * INTO acc FROM public.student_feeding_accounts
  WHERE school_id=p_school_id AND student_id=p_student_id AND academic_year=yr AND term=tm
  FOR UPDATE;
  IF acc.id IS NULL THEN
    SELECT * INTO settings FROM public.feeding_fee_settings
    WHERE school_id=p_school_id AND academic_year=yr AND term=tm AND class_level=stu.class_level;
    INSERT INTO public.student_feeding_accounts
      (school_id,student_id,academic_year,term,class_level,daily_rate,feeding_days)
    VALUES (p_school_id,p_student_id,yr,tm,stu.class_level,
            COALESCE(settings.daily_rate,0),COALESCE(settings.feeding_days,0))
    RETURNING * INTO acc;
  END IF;
  PERFORM public.record_feeding_fee_payment(acc.id,p_amount,CURRENT_DATE,p_payment_method,p_reference_number,p_received_by,p_remarks);
  SELECT * INTO pay FROM public.feeding_fee_payments
  WHERE account_id=acc.id ORDER BY created_at DESC LIMIT 1;
  RETURN pay;
END;
$$;

CREATE OR REPLACE FUNCTION public.void_school_fee_payment(
  _payment_id uuid,_reason text,_voided_by text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE p public.fee_payments%ROWTYPE;
BEGIN
  SELECT * INTO p FROM public.fee_payments WHERE id=_payment_id;
  IF p.id IS NULL THEN RAISE EXCEPTION 'Payment not found'; END IF;
  IF NOT public.can_configure_finance(auth.uid(),p.school_id) THEN RAISE EXCEPTION 'Not authorised'; END IF;
  IF p.is_voided THEN RAISE EXCEPTION 'Payment is already voided'; END IF;
  IF btrim(COALESCE(_reason,''))='' THEN RAISE EXCEPTION 'A void reason is required'; END IF;
  UPDATE public.fee_payments
  SET is_voided=true,voided_at=now(),void_reason=_reason,
      voided_by=COALESCE(_voided_by,auth.uid()::text),
      voided_by_user=auth.uid()
  WHERE id=_payment_id;
  RETURN jsonb_build_object('payment_id',_payment_id,'voided',true);
END;
$$;

CREATE OR REPLACE FUNCTION public.void_feeding_fee_payment(
  _payment_id uuid,_reason text,_voided_by text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE p public.feeding_fee_payments%ROWTYPE;
BEGIN
  SELECT * INTO p FROM public.feeding_fee_payments WHERE id=_payment_id;
  IF p.id IS NULL THEN RAISE EXCEPTION 'Payment not found'; END IF;
  IF NOT public.can_configure_finance(auth.uid(),p.school_id) THEN RAISE EXCEPTION 'Not authorised'; END IF;
  IF p.is_voided THEN RAISE EXCEPTION 'Payment is already voided'; END IF;
  IF btrim(COALESCE(_reason,''))='' THEN RAISE EXCEPTION 'A void reason is required'; END IF;
  UPDATE public.feeding_fee_payments
  SET is_voided=true,voided_at=now(),void_reason=_reason,
      voided_by=COALESCE(_voided_by,auth.uid()::text),
      voided_by_user=auth.uid()
  WHERE id=_payment_id;
  RETURN jsonb_build_object('payment_id',_payment_id,'voided',true);
END;
$$;

-- School creation and activation functions
CREATE OR REPLACE FUNCTION public.create_school_with_credentials(
  school_name text,school_logo_url text,school_code text,school_subscription_status boolean,
  school_subscription_expiry date,school_theme_color text,school_is_locked boolean,
  school_level text,credential_email text,credential_password_hash text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE sid uuid;
BEGIN
  IF NOT public.has_role(auth.uid(),'super_admin'::public.app_role) THEN
    RAISE EXCEPTION 'Only super admins can create schools';
  END IF;
  INSERT INTO public.schools
    (name,logo_url,school_code,subscription_status,subscription_expiry,theme_color,is_locked,school_level)
  VALUES
    (school_name,school_logo_url,school_code,school_subscription_status,school_subscription_expiry,
     school_theme_color,school_is_locked,school_level)
  RETURNING id INTO sid;
  INSERT INTO public.school_credentials(school_id,admin_email,admin_password_hash)
  VALUES(sid,credential_email,credential_password_hash);
  INSERT INTO public.school_settings(school_id,school_name,logo_url)
  VALUES(sid,school_name,school_logo_url);
  RETURN sid;
END;
$$;

CREATE OR REPLACE FUNCTION public.protect_school_activation_fields()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
  IF public.has_role(auth.uid(),'super_admin'::public.app_role) THEN RETURN NEW; END IF;
  IF OLD.activated_at IS NOT NULL THEN RAISE EXCEPTION 'School is already activated'; END IF;
  IF NEW.activated_at IS NULL THEN RAISE EXCEPTION 'activated_at must be set'; END IF;
  IF NEW.name IS DISTINCT FROM OLD.name OR NEW.logo_url IS DISTINCT FROM OLD.logo_url
     OR NEW.school_code IS DISTINCT FROM OLD.school_code
     OR NEW.subscription_status IS DISTINCT FROM OLD.subscription_status
     OR NEW.subscription_expiry IS DISTINCT FROM OLD.subscription_expiry
     OR NEW.theme_color IS DISTINCT FROM OLD.theme_color
     OR NEW.is_locked IS DISTINCT FROM OLD.is_locked
     OR NEW.school_level IS DISTINCT FROM OLD.school_level
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Only activated_at may be changed during activation';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS protect_school_activation_fields ON public.schools;
CREATE TRIGGER protect_school_activation_fields
BEFORE UPDATE ON public.schools
FOR EACH ROW EXECUTE FUNCTION public.protect_school_activation_fields();

CREATE OR REPLACE FUNCTION public.void_school_fee_payment(_payment_id uuid,_reason text)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=public AS $$
  SELECT public.void_school_fee_payment(_payment_id,_reason,NULL::text);
$$;

CREATE OR REPLACE FUNCTION public.void_feeding_fee_payment(_payment_id uuid,_reason text)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=public AS $$
  SELECT public.void_feeding_fee_payment(_payment_id,_reason,NULL::text);
$$;

CREATE OR REPLACE FUNCTION public.protect_admin_message_fields()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
BEGIN
  IF public.has_role(auth.uid(),'super_admin'::public.app_role) THEN RETURN NEW; END IF;
  IF NEW.subject IS DISTINCT FROM OLD.subject OR NEW.message IS DISTINCT FROM OLD.message
     OR NEW.school_id IS DISTINCT FROM OLD.school_id OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Only is_read may be changed';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS protect_admin_message_fields ON public.admin_messages;
CREATE TRIGGER protect_admin_message_fields
BEFORE UPDATE ON public.admin_messages
FOR EACH ROW EXECUTE FUNCTION public.protect_admin_message_fields();

-- Indexes
CREATE INDEX idx_students_school ON public.students(school_id);
CREATE INDEX idx_students_class ON public.students(school_id,class_level);
CREATE INDEX idx_teachers_school ON public.teachers(school_id);
CREATE INDEX idx_classes_school ON public.classes(school_id);
CREATE INDEX idx_assignments_school ON public.teacher_class_assignments(school_id);
CREATE INDEX idx_scores_lookup ON public.scores(school_id,student_id,class_level,subject);
CREATE INDEX idx_reports_lookup ON public.class_teacher_reports(school_id,student_id,academic_year,term);
CREATE INDEX idx_enrollments_lookup ON public.student_enrollments(school_id,student_id,academic_year);
CREATE INDEX idx_promotions_lookup ON public.student_promotions(school_id,student_id,from_academic_year);
CREATE INDEX idx_admin_messages_school ON public.admin_messages(school_id,created_at);
CREATE INDEX idx_fee_structures_lookup ON public.fee_structures(school_id,academic_year,term,class_level);
CREATE INDEX idx_fee_structure_items_structure ON public.fee_structure_items(structure_id);
CREATE INDEX idx_student_fee_accounts_lookup ON public.student_fee_accounts(school_id,student_id,academic_year,term);
CREATE INDEX idx_student_fee_charges_account ON public.student_fee_charges(account_id);
CREATE INDEX idx_fee_discounts_account ON public.fee_discounts(account_id);
CREATE INDEX idx_fee_payments_lookup ON public.fee_payments(school_id,payment_date);
CREATE INDEX idx_fee_payments_account ON public.fee_payments(account_id);
CREATE INDEX idx_feeding_settings_lookup ON public.feeding_fee_settings(school_id,academic_year,term,class_level);
CREATE INDEX idx_feeding_accounts_lookup ON public.student_feeding_accounts(school_id,student_id,academic_year,term);
CREATE INDEX idx_feeding_payments_lookup ON public.feeding_fee_payments(school_id,payment_date);
CREATE INDEX idx_feeding_payments_account ON public.feeding_fee_payments(account_id);
CREATE INDEX idx_fee_receipts_school ON public.fee_receipts(school_id,issued_at);
CREATE INDEX idx_fee_audit_school ON public.fee_audit_logs(school_id,created_at);

-- Grants
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
GRANT SELECT ON public.schools, public.school_settings, public.level_subjects, public.super_admin_contact TO anon;
GRANT SELECT ON public.level_subjects, public.super_admin_contact TO authenticated;
GRANT SELECT ON public.schools, public.school_settings TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON
  public.user_roles, public.students, public.teachers, public.classes,
  public.teacher_class_assignments, public.scores, public.class_teacher_reports,
  public.student_enrollments, public.student_promotions, public.admin_messages
TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON
  public.fee_types, public.fee_structures, public.fee_structure_items,
  public.student_fee_accounts, public.student_fee_charges, public.fee_discounts,
  public.fee_payments, public.feeding_fee_settings, public.student_feeding_accounts,
  public.feeding_fee_payments, public.fee_receipts, public.fee_audit_logs,
  public.school_credentials
TO authenticated;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated, service_role;
GRANT SELECT ON
  public.student_financial_statement, public.student_arrears_report,
  public.daily_collection_report, public.payment_method_report,
  public.voided_payments_detailed_report, public.financial_dashboard
TO authenticated, service_role;

REVOKE EXECUTE ON FUNCTION public.record_school_fee_payment(uuid,numeric,date,text,text,text,text) FROM anon, public;
REVOKE EXECUTE ON FUNCTION public.record_feeding_fee_payment(uuid,numeric,date,text,text,text,text) FROM anon, public;
REVOKE EXECUTE ON FUNCTION public.record_school_fee_payment(uuid,uuid,numeric,text,text,text,text,text,text) FROM anon, public;
REVOKE EXECUTE ON FUNCTION public.record_feeding_fee_payment(uuid,uuid,numeric,text,text,text,text,text,text) FROM anon, public;
REVOKE EXECUTE ON FUNCTION public.void_school_fee_payment(uuid,text,text) FROM anon, public;
REVOKE EXECUTE ON FUNCTION public.void_feeding_fee_payment(uuid,text,text) FROM anon, public;
REVOKE EXECUTE ON FUNCTION public.void_school_fee_payment(uuid,text) FROM anon, public;
REVOKE EXECUTE ON FUNCTION public.void_feeding_fee_payment(uuid,text) FROM anon, public;

GRANT EXECUTE ON FUNCTION public.record_school_fee_payment(uuid,numeric,date,text,text,text,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.record_feeding_fee_payment(uuid,numeric,date,text,text,text,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.record_school_fee_payment(uuid,uuid,numeric,text,text,text,text,text,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.record_feeding_fee_payment(uuid,uuid,numeric,text,text,text,text,text,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.void_school_fee_payment(uuid,text,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.void_feeding_fee_payment(uuid,text,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.void_school_fee_payment(uuid,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.void_feeding_fee_payment(uuid,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_school_with_credentials(text,text,text,boolean,date,text,boolean,text,text,text) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.create_school_with_credentials(text,text,text,boolean,date,text,boolean,text,text,text) FROM public;

-- Storage: logos are public; student photographs remain private and are signed only at display/export boundaries
INSERT INTO storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
VALUES
  ('school-logos','school-logos',true,5242880,ARRAY['image/jpeg','image/png','image/webp']),
  ('student-photos','student-photos',false,5242880,ARRAY['image/jpeg','image/png','image/webp'])
ON CONFLICT (id) DO UPDATE SET
  public=EXCLUDED.public,
  file_size_limit=EXCLUDED.file_size_limit,
  allowed_mime_types=EXCLUDED.allowed_mime_types;

CREATE POLICY school_logos_public_read ON storage.objects FOR SELECT
USING (bucket_id='school-logos');
CREATE POLICY school_logos_authenticated_manage ON storage.objects FOR ALL TO authenticated
USING (bucket_id='school-logos')
WITH CHECK (bucket_id='school-logos');

CREATE POLICY student_photos_school_read ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id='student-photos'
  AND (storage.foldername(name))[1] IN (
    SELECT id::text FROM public.schools
    WHERE public.user_in_school(auth.uid(),id)
  )
);
CREATE POLICY student_photos_school_manage ON storage.objects FOR ALL TO authenticated
USING (
  bucket_id='student-photos'
  AND (storage.foldername(name))[1] IN (
    SELECT id::text FROM public.schools
    WHERE public.user_in_school(auth.uid(),id)
  )
)
WITH CHECK (
  bucket_id='student-photos'
  AND (storage.foldername(name))[1] IN (
    SELECT id::text FROM public.schools
    WHERE public.user_in_school(auth.uid(),id)
  )
);

COMMIT;
