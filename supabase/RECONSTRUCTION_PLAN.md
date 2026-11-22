# Supabase Database Reconstruction Plan

## Approval gate

No live database operation is being requested or executed by this stage. The deliverable is:

- `/workspaces/eduportal/supabase/migrations/20261122000000_complete_database_reconstruction.sql`
- This preservation and cutover plan

Approval must cover the canonical finance contract, RLS matrix, legacy-record mapping rules, and the application/RPC signature changes before any migration is run.

## Canonical decisions

1. `public.app_role` is the single role enum: `admin`, `teacher`, `super_admin`, `accountant`.
2. Every business row belongs to exactly one non-null `school_id`.
3. The canonical finance payment-to-account relationship uses `fee_payments.account_id` and `feeding_fee_payments.account_id`.
4. The canonical finance payment functions are the 7-argument `_account_id` RPC overloads. Legacy 9-argument school/student overloads remain compatibility wrappers and should be removed after the application is updated.
5. Finance totals are derived by recalculation triggers from non-voided payments, discounts, and charges.
6. Fee and payment reports use security-invoker views, so underlying RLS is authoritative.
7. `students.photo_url` stores only a private object path. Signed URLs are generated only for display or export.
8. Public school metadata remains readable for login and school selection; credentials, teacher access codes, finance data, and student photos require protected access.

## Existing-data backup

Before any live change:

1. Put the application in maintenance mode.
2. Export a full logical backup of the live database, including schemas and storage metadata:
   - `pg_dump --format=custom --no-owner --no-acl`
   - full `auth.users`, `storage.buckets`, and `storage.objects` export if permitted by the database role
3. Export each public table to versioned CSV or Parquet for independent verification.
4. Export storage objects to a separate immutable backup, including the object owner and private/public status.
5. Record row counts, UUID sets, totals, and database migration state before and after migration.
6. Store all backups outside Supabase and verify restoration in a disposable staging project.

## Conflict resolution and data mapping

### School scope

- Assign every existing row to a school before reconstruction. Where rows already have `school_id`, preserve it.
- For legacy null school rows, create a one-time mapping reviewed by the school administrator. Do not infer school ownership from selected UI state.
- Do not proceed if a row cannot be assigned unambiguously.
- Preserve original IDs; only create new IDs for records that do not already have UUID identities.

### Finance

Map legacy and conflicting variants into the canonical tables:

1. Use `fee_structures` as the canonical school fee structure.
2. Unify `fee_structure_items.structure_id` and `fee_type_name`.
3. Merge legacy account variants into `student_fee_accounts` keyed by:
   `(school_id, student_id, academic_year, term)`.
4. Merge legacy payment variants into `fee_payments.account_id` or `feeding_fee_payments.account_id`.
5. If an old row has `fee_account_id` but no account, resolve it against the canonical key and set `account_id`.
6. Preserve void state as `is_voided`, `voided_at`, `voided_by_user`, `void_reason`.
7. Preserve receipt numbers and issue timestamps.
8. Recalculate all account totals only after payment, discount, and charge rows are mapped.
9. Quarantine orphaned or cross-school records instead of guessing ownership.

### Students and results

- Preserve student UUIDs and `index_number`.
- Preserve the private object path in `students.photo_url`; do not import signed URLs.
- Remap `scores`, `class_teacher_reports`, and student enrollments to the same school as their student.
- Reject or quarantine cross-school student/score/class/assignment combinations.
- Merge duplicate promotion records according to `(school_id, student_id, to_academic_year, action)` while retaining audit provenance.

### Roles and credentials

- Reconcile `user_roles` as one role row per user/school/role.
- Assign super admins `school_id = NULL`; assign school admins/accountants/teachers to exactly one school.
- Move legacy credential fields into `school_credentials`; remove credentials from public school query results.
- Link teachers to Auth users only when the mapping is unambiguous.

## Staging migration procedure

1. Create a disposable staging Supabase project.
2. Apply the complete reconstruction migration.
3. Run SQL smoke tests for table, view, function, trigger, grant, and RLS definitions.
4. Import a sanitized copy of live public and auth rows.
5. Execute a record-preservation transform in staging, not in production.
6. Verify:
   - row counts and IDs for all preserved entities;
   - no cross-school foreign-key combinations;
   - no orphaned finance accounts/payments/receipts;
   - payment totals equal non-voided payment sums;
   - discount totals equal non-voided discount sums;
   - arrears views reconcile to account balances;
   - all school isolation queries return only the expected school;
   - private photo objects are readable only through signed URLs.
7. Run browser automation for login, student photos, score entry, promotion, fee recording, voiding, and reports.

## Application alignment

Before cutover, update application code to use the canonical 7-argument finance RPCs and canonical `account_id` columns. Remove fallback payload candidates after verification.

Update the generated Supabase types from the staging schema. Remove direct anonymous access assumptions for protected teachers and credentials.

## Cutover

1. Freeze writes and verify the live backup.
2. Apply the reconstruction and preservation transformation in a transaction or short maintenance window.
3. Run reconciliation and RLS smoke tests immediately.
4. Deploy application code generated from the staging schema.
5. Verify critical workflows with a super-admin and a test admin/accountant/teacher in two separate schools.
6. Keep the legacy database backup available for the agreed rollback window.

If reconciliation fails, stop cutover, leave the live database unchanged where possible, restore the application to the prior build, and use the verified backup to recover the prior database state.

## Rollback

Rollback means restoring the pre-change logical backup and redeploying the prior application build. Do not run a destructive reverse migration over live records. Retain the staging reconciliation report and all transformed row manifests for incident review.
