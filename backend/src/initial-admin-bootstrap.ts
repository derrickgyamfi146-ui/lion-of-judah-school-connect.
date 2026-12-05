import { hashAdminActivationCode, requireAdminActivationPepper } from "./admin-activation-code.js";

export interface BootstrapDatabase {
  query(
    statement: string,
    values?: unknown[],
  ): Promise<{ rows: Record<string, unknown>[] }>;
}

export interface InitialSchoolAdminInput {
  schoolName: string;
  adminDisplayName: string;
  supabaseUserId: string;
  operatorReference: string;
  activationCode: string;
  activationCodePepper: string;
  locale?: string;
}

export interface InitialSchoolAdminResult {
  schoolId: string;
  adminUserId: string;
  membershipId: string;
}

function boundedText(
  value: string,
  field: string,
  minimum: number,
  maximum: number,
): string {
  const normalized = value.trim();
  if (
    normalized.length < minimum ||
    normalized.length > maximum ||
    /[\u0000-\u001f\u007f]/.test(normalized)
  ) {
    throw new TypeError(`${field} must contain ${minimum} to ${maximum} valid characters.`);
  }
  return normalized;
}

export function validateInitialSchoolAdminInput(
  input: InitialSchoolAdminInput,
): InitialSchoolAdminInput {
  const schoolName = boundedText(input.schoolName, "School name", 2, 180);
  const adminDisplayName = boundedText(
    input.adminDisplayName,
    "Administrator display name",
    1,
    160,
  );
  const supabaseUserId = boundedText(input.supabaseUserId, "Supabase user ID", 36, 36).toLowerCase();
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(supabaseUserId)) {
    throw new TypeError("Supabase user ID must be a valid UUID.");
  }
  const operatorReference = boundedText(
    input.operatorReference,
    "Operator reference",
    2,
    160,
  );
  const activationCode = boundedText(
    input.activationCode,
    "Administrator activation code",
    8,
    8,
  );
  if (!/^\d{8}$/.test(activationCode)) {
    throw new TypeError("Administrator activation code must be exactly eight digits.");
  }
  const activationCodePepper = requireAdminActivationPepper(input.activationCodePepper);
  const locale = boundedText(input.locale ?? "en-GH", "Locale", 2, 24);

  return { schoolName, adminDisplayName, supabaseUserId, operatorReference, activationCode, activationCodePepper, locale };
}

/**
 * Creates the first school and first school administrator inside one transaction.
 *
 * The caller must connect using the trusted schema-owner/operator database
 * account, not the mobile/runtime school_app_api role. The function refuses
 * to bootstrap any database that already contains a school, account, or
 * membership. It intentionally has no update/upsert path.
 */
export async function bootstrapInitialSchoolAdmin(
  db: BootstrapDatabase,
  untrustedInput: InitialSchoolAdminInput,
): Promise<InitialSchoolAdminResult> {
  const input = validateInitialSchoolAdminInput(untrustedInput);

  await db.query("BEGIN");
  try {
    await db.query("SET LOCAL lock_timeout = '10s'");
    await db.query(
      "SELECT pg_advisory_xact_lock(hashtext($1))",
      ["lion_of_judah_initial_school_admin_bootstrap"],
    );

    const roleResult = await db.query(
      `SELECT current_user AS role_name,
              pg_has_role(current_user, 'school_app_api', 'MEMBER') AS is_runtime_api_role,
              (
                SELECT count(*) = 5 AND bool_and(c.relowner = (
                  SELECT oid FROM pg_roles WHERE rolname = current_user
                ))
                  FROM pg_class c
                  JOIN pg_namespace n ON n.oid = c.relnamespace
                 WHERE n.nspname = 'public'
                   AND c.relkind IN ('r','p')
                   AND c.relname IN ('schools','user_accounts','school_memberships','audit_events','admin_activation_codes')
              ) AS owns_bootstrap_tables`,
    );
    const role = roleResult.rows[0];
    if (!role || role.is_runtime_api_role === true || role.is_runtime_api_role === "t") {
      throw new Error("Refusing to bootstrap with the app's runtime database role.");
    }
    if (role.owns_bootstrap_tables !== true && role.owns_bootstrap_tables !== "t") {
      throw new Error(
        "The database connection must be the trusted owner of the school, account, membership, and audit tables.",
      );
    }

    const existing = await db.query(
      `SELECT
         (SELECT count(*)::int FROM public.schools) AS school_count,
         (SELECT count(*)::int FROM public.user_accounts) AS account_count,
         (SELECT count(*)::int FROM public.school_memberships) AS membership_count`,
    );
    const counts = existing.rows[0];
    if (
      !counts ||
      Number(counts.school_count) !== 0 ||
      Number(counts.account_count) !== 0 ||
      Number(counts.membership_count) !== 0
    ) {
      throw new Error(
        "Initial setup is allowed only on an empty school database. No records were changed.",
      );
    }

    const schoolResult = await db.query(
      "INSERT INTO public.schools (name, locale) VALUES ($1, $2) RETURNING id::text AS id",
      [input.schoolName, input.locale],
    );
    const schoolId = schoolResult.rows[0]?.id;
    if (typeof schoolId !== "string" || schoolId.length === 0) {
      throw new Error("The database did not return the new school ID.");
    }

    const userResult = await db.query(
      `INSERT INTO public.user_accounts (identity_subject, display_name, account_active)
       VALUES ($1, $2, true)
       RETURNING id::text AS id`,
      [input.supabaseUserId, input.adminDisplayName],
    );
    const adminUserId = userResult.rows[0]?.id;
    if (typeof adminUserId !== "string" || adminUserId.length === 0) {
      throw new Error("The database did not return the administrator account ID.");
    }

    const membershipResult = await db.query(
      `INSERT INTO public.school_memberships (school_id, user_id, role, status)
       VALUES ($1, $2, 'school_admin', 'pending')
       RETURNING id::text AS id`,
      [schoolId, adminUserId],
    );
    const membershipId = membershipResult.rows[0]?.id;
    if (typeof membershipId !== "string" || membershipId.length === 0) {
      throw new Error("The database did not return the administrator membership ID.");
    }


    const codeHash = hashAdminActivationCode(input.activationCode, input.activationCodePepper);
    await db.query(
      `INSERT INTO public.admin_activation_codes
         (school_id, user_id, membership_id, code_sha256, expires_at)
       VALUES ($1, $2, $3, $4, now() + interval '48 hours')`,
      [schoolId, adminUserId, membershipId, codeHash],
    );

    await db.query(
      `INSERT INTO public.audit_events
         (school_id, actor_user_id, action, entity_type, entity_id, details)
       VALUES ($1, NULL, 'initial_school_admin_created_pending_activation',
               'school_membership', $2, $3::jsonb)`,
      [
        schoolId,
        membershipId,
        JSON.stringify({
          provisioning_method: "trusted_operator_cli",
          activation_required: true,
          activation_code_lifetime_hours: 48,
          operator_reference: input.operatorReference,
          database_role: String(role.role_name ?? "unknown"),
        }),
      ],
    );

    await db.query("COMMIT");
    return { schoolId, adminUserId, membershipId };
  } catch (error) {
    try {
      await db.query("ROLLBACK");
    } catch {
      // Preserve the original provisioning error.
    }
    throw error;
  }
}
