/*
 * GATED DATA-MIGRATION TEMPLATE - NOT AN EXECUTABLE MIGRATION
 *
 * This file is intentionally outside supabase/migrations/ and contains no
 * INSERT, UPDATE, DELETE, TRUNCATE, DDL, or storage mutation statements.
 * It does not move data.
 *
 * Why it is gated:
 *   - The live Supabase schema and rows were not available for inspection.
 *   - Existing rows may have NULL school_id; assigning their school requires
 *     an administrator-approved mapping, not an inference from UI state.
 *   - Legacy fee_receipts and fee_account_id / fee_structure_id variants do
 *     not match the reconstruction's payment_kind / account_id contract.
 *   - The reconstruction omits the historical feeding_fee_charges table.
 *
 * Intended review setup:
 *   1. Restore a production backup to a disposable Supabase staging project.
 *   2. Expose the restored source tables under schema "legacy" without
 *      modifying their rows. Apply the reconstruction schema to public only
 *      in that disposable project.
 *   3. Run this file only as a review/inventory script. It is not a migration.
 *   4. Resolve every reported conflict and obtain review before writing a
 *      separate, versioned data-transform script.
 */

-- A. Expected source/destination table inventory.
-- "feeding_fee_charges" is included as a known source table that has no
-- destination in the reconstruction schema.
WITH expected(table_name, disposition) AS (
  VALUES
    ('schools', 'same table; retain IDs and school metadata'),
    ('school_credentials', 'same table; sensitive credentials need protected handling'),
    ('user_roles', 'same table; preserve auth user IDs and review role/school uniqueness'),
    ('students', 'same table; preserve IDs, index_number, attendance_days, photo_url'),
    ('teachers', 'same table; preserve IDs/access codes; review auth_user_id links'),
    ('classes', 'same table; preserve IDs and school scope'),
    ('teacher_class_assignments', 'same table; preserve IDs and validate both relationships'),
    ('scores', 'same table; preserve IDs and validate student school'),
    ('school_settings', 'same table; preserve logo_url and all settings'),
    ('class_teacher_reports', 'same table; preserve IDs and validate student/teacher scope'),
    ('level_subjects', 'same table; global/shared rows; no school_id in target'),
    ('student_enrollments', 'same table; preserve history and IDs'),
    ('student_promotions', 'same table; preserve audit rows; inspect new uniqueness rule'),
    ('admin_messages', 'same table; preserve messages and read state'),
    ('super_admin_contact', 'same table; review public visibility separately'),
    ('fee_types', 'same table; may not exist in older source schemas'),
    ('fee_structures', 'same table; preserve IDs and totals; inspect uniqueness conflicts'),
    ('fee_structure_items', 'rename fee_structure_id to structure_id where present'),
    ('student_fee_accounts', 'rename fee_structure_id to structure_id; recalculate derived values'),
    ('student_fee_charges', 'rename fee_account_id to account_id; preserve charges'),
    ('fee_discounts', 'rename fee_account_id to account_id; retain void/audit fields'),
    ('fee_payments', 'rename fee_account_id to account_id; retain void/receipt provenance'),
    ('fee_receipts', 'manual transform required: legacy receipt_data vs canonical payment_kind fields'),
    ('fee_audit_logs', 'map legacy action/entity/details and before/after fields without dropping provenance'),
    ('feeding_fee_settings', 'same table; preserve rates and term/class keys'),
    ('student_feeding_accounts', 'map excluded/is_excluded; recalculate from rates and non-voided payments'),
    ('feeding_fee_charges', 'NO DESTINATION TABLE in reconstruction; stop until explicitly resolved'),
    ('feeding_fee_payments', 'rename fee_account_id to account_id; retain void/receipt provenance')
)
SELECT e.table_name,
       e.disposition,
       EXISTS (
         SELECT 1 FROM information_schema.tables t
         WHERE t.table_schema = 'legacy' AND t.table_name = e.table_name
           AND t.table_type = 'BASE TABLE'
       ) AS source_table_present,
       EXISTS (
         SELECT 1 FROM information_schema.tables t
         WHERE t.table_schema = 'public' AND t.table_name = e.table_name
           AND t.table_type = 'BASE TABLE'
       ) AS destination_table_present
FROM expected e
ORDER BY e.table_name;

-- B. Source and destination column inventory.
-- Review this output for every source-only and destination-only field before
-- authoring transforms. Generated columns in public must not be inserted.
WITH expected(table_name) AS (
  VALUES
    ('schools'), ('school_credentials'), ('user_roles'), ('students'),
    ('teachers'), ('classes'), ('teacher_class_assignments'), ('scores'),
    ('school_settings'), ('class_teacher_reports'), ('level_subjects'),
    ('student_enrollments'), ('student_promotions'), ('admin_messages'),
    ('super_admin_contact'), ('fee_types'), ('fee_structures'),
    ('fee_structure_items'), ('student_fee_accounts'), ('student_fee_charges'),
    ('fee_discounts'), ('fee_payments'), ('fee_receipts'), ('fee_audit_logs'),
    ('feeding_fee_settings'), ('student_feeding_accounts'),
    ('feeding_fee_charges'), ('feeding_fee_payments')
)
SELECT e.table_name,
       COALESCE(l.column_name, p.column_name) AS column_name,
       l.data_type AS legacy_data_type,
       p.data_type AS destination_data_type,
       CASE
         WHEN l.column_name IS NULL THEN 'destination-only: review default/generated semantics'
         WHEN p.column_name IS NULL THEN 'source-only: map explicitly or preserve in audit archive'
         WHEN l.data_type IS DISTINCT FROM p.data_type THEN 'type differs: explicit conversion/review required'
         ELSE 'same name/type: candidate only; still verify semantics'
       END AS review
FROM expected e
LEFT JOIN information_schema.columns l
  ON l.table_schema = 'legacy' AND l.table_name = e.table_name
LEFT JOIN information_schema.columns p
  ON p.table_schema = 'public' AND p.table_name = e.table_name
 AND p.column_name = l.column_name
WHERE l.column_name IS NOT NULL
UNION ALL
SELECT e.table_name, p.column_name, NULL, p.data_type,
       'destination-only: review default/generated semantics'
FROM expected e
JOIN information_schema.columns p
  ON p.table_schema = 'public' AND p.table_name = e.table_name
LEFT JOIN information_schema.columns l
  ON l.table_schema = 'legacy' AND l.table_name = e.table_name
 AND l.column_name = p.column_name
WHERE l.column_name IS NULL
ORDER BY table_name, column_name;

-- Known semantic renames/transformations to review in addition to the
-- same-name column inventory above.
WITH aliases(table_name, source_column, destination_column, handling) AS (
  VALUES
    ('fee_structure_items', 'fee_structure_id', 'structure_id',
     'Rename only after confirming the referenced structure has the same school_id.'),
    ('student_fee_accounts', 'fee_structure_id', 'structure_id',
     'Rename only after confirming the referenced structure has the same school_id.'),
    ('student_fee_charges', 'fee_account_id', 'account_id',
     'Also map legacy fee_type/fee_structure_id/source fields; archive any fields without a target.'),
    ('fee_discounts', 'fee_account_id', 'account_id',
     'Keep void history and authorizer provenance; do not combine duplicate discounts.'),
    ('fee_payments', 'fee_account_id', 'account_id',
     'Keep void, balance, actor, and receipt provenance; map only to a verified same-student account.'),
    ('feeding_fee_payments', 'fee_account_id', 'account_id',
     'Keep void, balance, actor, and receipt provenance; map only to a verified same-student account.'),
    ('student_feeding_accounts', 'excluded', 'is_excluded',
     'Preserve both legacy exclusion flags if present; never infer or clear exclusion.'),
    ('fee_receipts', 'receipt_data', 'payment_id',
     'Decode and verify every field and the unique matching payment; manual review required.'),
    ('schools', 'logo_url', 'logo_url',
     'Preserve the object path and verify the referenced bucket/object exists.'),
    ('students', 'photo_url', 'photo_url',
     'Preserve a private object path, not an expiring signed URL; verify bucket and school path.')
)
SELECT a.table_name, a.source_column, a.destination_column, a.handling,
       EXISTS (
         SELECT 1 FROM information_schema.columns c
         WHERE c.table_schema = 'legacy' AND c.table_name = a.table_name
           AND c.column_name = a.source_column
       ) AS source_column_present,
       EXISTS (
         SELECT 1 FROM information_schema.columns c
         WHERE c.table_schema = 'public' AND c.table_name = a.table_name
           AND c.column_name = a.destination_column
       ) AS destination_column_present
FROM aliases a
ORDER BY a.table_name, a.source_column;

-- C. Generate (do not execute automatically) row-count and preserved-ID
-- comparison statements for tables with an id column in both schemas.
-- Copy the generated SELECT statements into a separate review window.
WITH candidate(table_name) AS (
  VALUES
    ('schools'), ('school_credentials'), ('user_roles'), ('students'),
    ('teachers'), ('classes'), ('teacher_class_assignments'), ('scores'),
    ('school_settings'), ('class_teacher_reports'), ('level_subjects'),
    ('student_enrollments'), ('student_promotions'), ('admin_messages'),
    ('super_admin_contact'), ('fee_types'), ('fee_structures'),
    ('fee_structure_items'), ('student_fee_accounts'), ('student_fee_charges'),
    ('fee_discounts'), ('fee_payments'), ('fee_receipts'), ('fee_audit_logs'),
    ('feeding_fee_settings'), ('student_feeding_accounts'), ('feeding_fee_payments')
)
SELECT c.table_name,
       format(
         'SELECT %L AS table_name, (SELECT count(*) FROM legacy.%I) AS source_count, ' ||
         '(SELECT count(*) FROM public.%I) AS destination_count, ' ||
         '(SELECT count(*) FROM (SELECT id FROM legacy.%I EXCEPT SELECT id FROM public.%I) x) AS source_ids_missing_in_destination, ' ||
         '(SELECT count(*) FROM (SELECT id FROM public.%I EXCEPT SELECT id FROM legacy.%I) x) AS destination_ids_not_in_source;',
         c.table_name, c.table_name, c.table_name, c.table_name, c.table_name,
         c.table_name, c.table_name
       ) AS review_query
FROM candidate c
WHERE EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'legacy' AND table_name = c.table_name
          AND column_name = 'id'
      )
  AND EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = c.table_name
          AND column_name = 'id'
      )
ORDER BY c.table_name;

-- Generate source duplicate-key checks for known business uniqueness rules.
-- These generated SELECTs are review statements, not automatically executed.
WITH keys(table_name, key_columns) AS (
  VALUES
    ('schools', ARRAY['school_code']::text[]),
    ('user_roles', ARRAY['user_id','role','school_id']::text[]),
    ('students', ARRAY['school_id','index_number']::text[]),
    ('teachers', ARRAY['school_id','access_code']::text[]),
    ('classes', ARRAY['school_id','name']::text[]),
    ('teacher_class_assignments', ARRAY['school_id','teacher_id','class_id']::text[]),
    ('scores', ARRAY['school_id','student_id','class_level','subject']::text[]),
    ('school_settings', ARRAY['school_id']::text[]),
    ('class_teacher_reports', ARRAY['school_id','student_id','term','academic_year']::text[]),
    ('student_enrollments', ARRAY['school_id','student_id','academic_year']::text[]),
    ('fee_structures', ARRAY['school_id','academic_year','term','class_level']::text[]),
    ('fee_structure_items', ARRAY['fee_structure_id','fee_type']::text[]),
    ('student_fee_accounts', ARRAY['school_id','student_id','academic_year','term']::text[]),
    ('feeding_fee_settings', ARRAY['school_id','academic_year','term','class_level']::text[]),
    ('student_feeding_accounts', ARRAY['school_id','student_id','academic_year','term']::text[]),
    ('fee_receipts', ARRAY['receipt_number']::text[])
)
SELECT k.table_name,
       format(
         'SELECT %L AS table_name, %s, count(*) AS duplicate_count ' ||
         'FROM legacy.%I t GROUP BY %s HAVING count(*) > 1;',
         k.table_name,
         string_agg(format('t.%I', c.column_name), ', ' ORDER BY c.ordinality),
         k.table_name,
         string_agg(format('t.%I', c.column_name), ', ' ORDER BY c.ordinality)
       ) AS review_query
FROM keys k
CROSS JOIN LATERAL unnest(k.key_columns) WITH ORDINALITY AS c(column_name, ordinality)
WHERE NOT EXISTS (
  SELECT 1
  FROM unnest(k.key_columns) required(column_name)
  WHERE NOT EXISTS (
    SELECT 1 FROM information_schema.columns actual
    WHERE actual.table_schema = 'legacy'
      AND actual.table_name = k.table_name
      AND actual.column_name = required.column_name
  )
)
GROUP BY k.table_name
ORDER BY k.table_name;

-- D. Generate school-ownership review queries where the source has school_id.
-- A nonzero NULL/cross-school count is a stop condition; do not infer school
-- ownership from selected-school state, filenames, or user-editable fields.
WITH scoped(table_name) AS (
  VALUES
    ('students'), ('teachers'), ('classes'), ('teacher_class_assignments'),
    ('scores'), ('school_settings'), ('class_teacher_reports'),
    ('student_enrollments'), ('student_promotions'), ('admin_messages'),
    ('fee_types'), ('fee_structures'), ('fee_structure_items'),
    ('student_fee_accounts'), ('student_fee_charges'), ('fee_discounts'),
    ('fee_payments'), ('fee_receipts'), ('fee_audit_logs'),
    ('feeding_fee_settings'), ('student_feeding_accounts'),
    ('feeding_fee_charges'), ('feeding_fee_payments')
)
SELECT s.table_name,
       format(
         'SELECT %L AS table_name, count(*) FILTER (WHERE school_id IS NULL) AS null_school_id_count, ' ||
         'count(*) FILTER (WHERE school_id IS NOT NULL AND NOT EXISTS ' ||
         '(SELECT 1 FROM legacy.schools p WHERE p.id = t.school_id)) AS missing_school_count FROM legacy.%I t;',
         s.table_name, s.table_name
       ) AS review_query
FROM scoped s
WHERE EXISTS (
  SELECT 1 FROM information_schema.columns
  WHERE table_schema = 'legacy' AND table_name = s.table_name
    AND column_name = 'school_id'
)
ORDER BY s.table_name;

-- E. Target-side relationship and cross-school checks.
-- These checks must return zero rows before cutover. Review any nonzero result;
-- do not delete, reassign, or merge records automatically.
SELECT 'students_without_school' AS issue, s.id AS record_id, s.school_id AS related_id
FROM public.students s
LEFT JOIN public.schools sc ON sc.id = s.school_id
WHERE sc.id IS NULL
UNION ALL
SELECT 'scores_student_missing_or_cross_school', x.id, x.student_id
FROM public.scores x
LEFT JOIN public.students s ON s.id = x.student_id AND s.school_id = x.school_id
WHERE s.id IS NULL
UNION ALL
SELECT 'reports_student_missing_or_cross_school', r.id, r.student_id
FROM public.class_teacher_reports r
LEFT JOIN public.students s ON s.id = r.student_id AND s.school_id = r.school_id
WHERE s.id IS NULL
UNION ALL
SELECT 'reports_teacher_missing_or_cross_school', r.id, r.teacher_id
FROM public.class_teacher_reports r
LEFT JOIN public.teachers t ON t.id = r.teacher_id AND t.school_id = r.school_id
WHERE t.id IS NULL
UNION ALL
SELECT 'assignment_teacher_missing_or_cross_school', a.id, a.teacher_id
FROM public.teacher_class_assignments a
LEFT JOIN public.teachers t ON t.id = a.teacher_id AND t.school_id = a.school_id
WHERE t.id IS NULL
UNION ALL
SELECT 'assignment_class_missing_or_cross_school', a.id, a.class_id
FROM public.teacher_class_assignments a
LEFT JOIN public.classes c ON c.id = a.class_id AND c.school_id = a.school_id
WHERE c.id IS NULL
UNION ALL
SELECT 'fee_payment_account_missing_or_cross_school', p.id, p.account_id
FROM public.fee_payments p
LEFT JOIN public.student_fee_accounts a
  ON a.id = p.account_id AND a.school_id = p.school_id AND a.student_id = p.student_id
WHERE a.id IS NULL
UNION ALL
SELECT 'feeding_payment_account_missing_or_cross_school', p.id, p.account_id
FROM public.feeding_fee_payments p
LEFT JOIN public.student_feeding_accounts a
  ON a.id = p.account_id AND a.school_id = p.school_id AND a.student_id = p.student_id
WHERE a.id IS NULL;

-- F. Receipt integrity and duplicate natural-key review.
-- The canonical receipt table is polymorphic. A legacy receipt row containing
-- receipt_data must be decoded and reconciled manually; matching receipt
-- numbers alone is not sufficient to determine payment_kind.
SELECT r.id, r.receipt_number, r.payment_kind, r.payment_id, r.school_id
FROM public.fee_receipts r
WHERE
  (r.payment_kind = 'school' AND NOT EXISTS (
     SELECT 1 FROM public.fee_payments p
     WHERE p.id = r.payment_id AND p.school_id = r.school_id
   ))
  OR
  (r.payment_kind = 'feeding' AND NOT EXISTS (
     SELECT 1 FROM public.feeding_fee_payments p
     WHERE p.id = r.payment_id AND p.school_id = r.school_id
   ));

SELECT school_id, student_id, academic_year, term, count(*) AS duplicate_count
FROM public.student_fee_accounts
GROUP BY school_id, student_id, academic_year, term
HAVING count(*) > 1;

SELECT school_id, student_id, academic_year, term, count(*) AS duplicate_count
FROM public.student_feeding_accounts
GROUP BY school_id, student_id, academic_year, term
HAVING count(*) > 1;

SELECT school_id, student_id, academic_year, count(*) AS duplicate_count
FROM public.student_enrollments
GROUP BY school_id, student_id, academic_year
HAVING count(*) > 1;

-- G. Reconcile canonical financial balances against payment/discount/charge
-- records. These are checks only; they do not recalculate or update balances.
SELECT a.id AS account_id, a.school_id, a.total_paid AS stored_total_paid,
       COALESCE(p.paid, 0) AS payment_total,
       a.total_discount AS stored_total_discount,
       COALESCE(d.discount, 0) AS discount_total,
       a.total_charged AS stored_total_charged,
       COALESCE(c.charged, 0) AS charge_total
FROM public.student_fee_accounts a
LEFT JOIN LATERAL (
  SELECT sum(amount) AS paid FROM public.fee_payments
  WHERE account_id = a.id AND NOT is_voided
) p ON true
LEFT JOIN LATERAL (
  SELECT sum(discount_amount) AS discount FROM public.fee_discounts
  WHERE account_id = a.id AND voided_at IS NULL
) d ON true
LEFT JOIN LATERAL (
  SELECT sum(amount) AS charged FROM public.student_fee_charges
  WHERE account_id = a.id
) c ON true
WHERE a.total_paid IS DISTINCT FROM COALESCE(p.paid, 0)
   OR a.total_discount IS DISTINCT FROM COALESCE(d.discount, 0)
   OR a.discount_amount IS DISTINCT FROM COALESCE(d.discount, 0)
   OR a.total_charged IS DISTINCT FROM COALESCE(c.charged, 0);

SELECT a.id AS account_id, a.school_id, a.total_paid AS stored_total_paid,
       COALESCE(p.paid, 0) AS payment_total,
       a.total_charged AS derived_charge,
       CASE WHEN a.is_excluded OR a.excluded
            THEN 0 ELSE a.daily_rate * a.feeding_days END AS expected_charge
FROM public.student_feeding_accounts a
LEFT JOIN LATERAL (
  SELECT sum(amount) AS paid FROM public.feeding_fee_payments
  WHERE account_id = a.id AND NOT is_voided
) p ON true
WHERE a.total_paid IS DISTINCT FROM COALESCE(p.paid, 0)
   OR a.total_charged IS DISTINCT FROM
      CASE WHEN a.is_excluded OR a.excluded
           THEN 0 ELSE a.daily_rate * a.feeding_days END;

-- Financial totals for before/after comparison. Run against both schemas,
-- changing the schema qualifier, and retain the output with the backup ID.
SELECT 'school_fees' AS ledger, school_id,
       count(*) AS payment_count,
       count(*) FILTER (WHERE is_voided) AS voided_count,
       COALESCE(sum(amount) FILTER (WHERE NOT is_voided), 0) AS non_voided_total,
       COALESCE(sum(amount) FILTER (WHERE is_voided), 0) AS voided_total
FROM public.fee_payments
GROUP BY school_id
UNION ALL
SELECT 'feeding_fees', school_id,
       count(*), count(*) FILTER (WHERE is_voided),
       COALESCE(sum(amount) FILTER (WHERE NOT is_voided), 0),
       COALESCE(sum(amount) FILTER (WHERE is_voided), 0)
FROM public.feeding_fee_payments
GROUP BY school_id
ORDER BY ledger, school_id;

-- H. Manual checks outside public-table copying:
--   * auth.users: preserve accounts/authentication separately using Supabase's
--     supported backup/restore process; never recreate password hashes from
--     application credentials. Keep user UUIDs stable for user_roles and
--     teachers.auth_user_id.
--   * user_roles: extend/map legacy enum values only after role ownership is
--     reviewed. Do not infer accountant/admin/super_admin privileges.
--   * storage.objects and object bytes: inventory both metadata and actual
--     bucket objects. Keep object keys stable; do not persist signed URLs.
--     Confirm each student's photo_url is an object path in the private
--     student-photos bucket. Preserve school logo paths and bucket visibility.
--   * RLS, functions, triggers, grants, and policies: these are schema/security
--     objects, not row data. Review the reconstruction definitions separately;
--     do not copy permissive legacy policies into the target.
--     The target exposes school metadata publicly, keeps student photos private,
--     and intends school-scoped predicates on protected rows. In particular,
--     review the school_logos_authenticated_manage policy before production:
--     the reconstruction currently permits any authenticated user to manage
--     objects in that bucket, without a school-folder predicate.
--   * school_id mapping: produce a reviewed source-row-ID -> school-ID mapping
--     for every NULL/ambiguous row, including finance, settings, and storage.
--   * unmatched source-only columns/tables: retain in an immutable archive or
--     map explicitly. In particular, resolve feeding_fee_charges before any
--     migration is approved.
