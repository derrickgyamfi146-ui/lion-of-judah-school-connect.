import type { Queryable } from "./database.js";

/**
 * Fail-closed production readiness check.
 *
 * A successful TCP/PostgreSQL connection is not enough: the runtime role must
 * be restricted, able to SET ROLE to school_app_api, and the deployed schema
 * must include the latest required fee-reversal migration.
 */
const READINESS_QUERY = `
  SELECT (
    NOT login_role.rolsuper
    AND NOT login_role.rolbypassrls
    AND NOT api_role.rolsuper
    AND NOT api_role.rolbypassrls
    AND pg_has_role(login_role.oid, api_role.oid, 'MEMBER')
    AND NOT EXISTS (
      SELECT 1
        FROM pg_class protected_table
        JOIN pg_namespace protected_schema
          ON protected_schema.oid = protected_table.relnamespace
       WHERE protected_schema.nspname = 'public'
         AND protected_table.relkind IN ('r', 'p')
         AND protected_table.relname::text = ANY(ARRAY[
           'schools',
           'user_accounts',
           'school_memberships',
           'school_classes',
           'students',
           'academic_years',
           'terms',
           'subjects',
           'staff_profiles',
           'teaching_assignments',
           'attendance_records',
           'sync_operation_receipts',
           'fee_invoices',
           'fee_payments',
           'fee_payment_reversals'
         ]::text[])
         AND (
           protected_table.relowner IN (login_role.oid, api_role.oid)
           OR NOT protected_table.relrowsecurity
         )
    )
    AND to_regclass('public.schools') IS NOT NULL
    AND to_regclass('public.user_accounts') IS NOT NULL
    AND to_regclass('public.school_memberships') IS NOT NULL
    AND to_regclass('public.school_classes') IS NOT NULL
    AND to_regclass('public.students') IS NOT NULL
    AND to_regclass('public.academic_years') IS NOT NULL
    AND to_regclass('public.terms') IS NOT NULL
    AND to_regclass('public.subjects') IS NOT NULL
    AND to_regclass('public.staff_profiles') IS NOT NULL
    AND to_regclass('public.teaching_assignments') IS NOT NULL
    AND to_regclass('public.attendance_records') IS NOT NULL
    AND to_regclass('public.sync_operation_receipts') IS NOT NULL
    AND to_regclass('public.fee_invoices') IS NOT NULL
    AND to_regclass('public.fee_payments') IS NOT NULL
    AND to_regclass('public.fee_payment_reversals') IS NOT NULL
    AND to_regprocedure('public.resolve_identity_subject(text)') IS NOT NULL
  ) AS ready
    FROM pg_roles login_role
    JOIN pg_roles api_role ON api_role.rolname = 'school_app_api'
   WHERE login_role.rolname = current_user
`;

export async function isSchoolDatabaseReady(
  database: Pick<Queryable, "query">,
): Promise<boolean> {
  try {
    const result = await database.query(READINESS_QUERY);
    return result.rows[0]?.ready === true;
  } catch {
    // Do not expose provider, schema or privilege details through /ready.
    return false;
  }
}
