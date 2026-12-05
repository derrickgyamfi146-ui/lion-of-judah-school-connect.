import { generateAdminActivationCode, hashAdminActivationCode } from "./admin-activation-code.js";
import { Client } from "pg";

const CONFIRMATION = "ISSUE_NEW_LION_OF_JUDAH_ADMIN_ACTIVATION";

function requiredEnvironment(name: string): string {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`Missing required environment variable: ${name}`);
  return value;
}

async function main(): Promise<void> {
  const databaseUrl = requiredEnvironment("ADMIN_ACTIVATION_DATABASE_URL");
  const schoolId = requiredEnvironment("ADMIN_ACTIVATION_SCHOOL_ID");
  const supabaseUserId = requiredEnvironment("ADMIN_ACTIVATION_SUPABASE_USER_ID");
  const operatorReference = requiredEnvironment("ADMIN_ACTIVATION_OPERATOR_REFERENCE");
  const activationCodePepper = requiredEnvironment("ADMIN_ACTIVATION_PEPPER");

  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(schoolId)) {
    throw new Error("ADMIN_ACTIVATION_SCHOOL_ID must be a valid school UUID.");
  }
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(supabaseUserId)) {
    throw new Error("ADMIN_ACTIVATION_SUPABASE_USER_ID must be a valid Supabase Auth user UUID.");
  }
  if (process.env.ADMIN_ACTIVATION_CONFIRMATION !== CONFIRMATION) {
    throw new Error(`Set ADMIN_ACTIVATION_CONFIRMATION=${CONFIRMATION} to confirm this operation.`);
  }
  if (
    process.env.ADMIN_ACTIVATION_DB_SSL === "false" &&
    process.env.NODE_ENV === "production"
  ) {
    throw new Error("TLS cannot be disabled for production activation-code issuance.");
  }

  const activationCode = generateAdminActivationCode();
  const codeHash = hashAdminActivationCode(activationCode, activationCodePepper);
  const client = new Client({
    connectionString: databaseUrl,
    ssl: process.env.ADMIN_ACTIVATION_DB_SSL === "false"
      ? false
      : { rejectUnauthorized: true },
    connectionTimeoutMillis: 10_000,
    statement_timeout: 15_000,
  });

  await client.connect();
  try {
    await client.query("BEGIN");
    try {
      await client.query("SET LOCAL lock_timeout = '10s'");
      await client.query(
        "SELECT pg_advisory_xact_lock(hashtext($1))",
        ["lion_of_judah_initial_admin_activation_reissue"],
      );

      const roleResult = await client.query(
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
                     AND c.relname IN (
                       'schools','user_accounts','school_memberships',
                       'audit_events','admin_activation_codes'
                     )
                ) AS owns_activation_tables`,
      );
      const role = roleResult.rows[0];
      if (!role || role.is_runtime_api_role === true || role.is_runtime_api_role === "t") {
        throw new Error("Refusing to issue a code with the app's runtime database role.");
      }
      if (role.owns_activation_tables !== true && role.owns_activation_tables !== "t") {
        throw new Error("The connection must own all protected initial-admin activation tables.");
      }

      const membership = await client.query(
        `SELECT sm.id::text AS membership_id, sm.user_id::text AS user_id
           FROM public.school_memberships sm
           JOIN public.user_accounts ua ON ua.id = sm.user_id
           JOIN public.schools s ON s.id = sm.school_id
          WHERE sm.school_id = $1
            AND ua.identity_subject = $2
            AND ua.account_active = true
            AND s.status = 'active'
            AND sm.role = 'school_admin'
            AND sm.status = 'pending'
          FOR UPDATE OF sm, ua, s`,
        [schoolId, supabaseUserId],
      );
      if (membership.rows.length !== 1) {
        throw new Error("No matching pending first-administrator membership was found. No code was issued.");
      }

      const userId = String(membership.rows[0].user_id);
      const membershipId = String(membership.rows[0].membership_id);

      // Invalidate prior unredeemed codes before creating the replacement.
      await client.query(
        `UPDATE public.admin_activation_codes
            SET expires_at = now()
          WHERE school_id = $1
            AND user_id = $2
            AND membership_id = $3
            AND redeemed_at IS NULL`,
        [schoolId, userId, membershipId],
      );
      await client.query(
        `INSERT INTO public.admin_activation_codes
           (school_id, user_id, membership_id, code_sha256, expires_at)
         VALUES ($1, $2, $3, $4, now() + interval '48 hours')`,
        [schoolId, userId, membershipId, codeHash],
      );
      await client.query(
        `INSERT INTO public.audit_events
           (school_id, actor_user_id, action, entity_type, entity_id, details)
         VALUES ($1, NULL, 'initial_school_admin_activation_code_reissued',
                 'school_membership', $2, $3::jsonb)`,
        [
          schoolId,
          membershipId,
          JSON.stringify({
            operator_reference: operatorReference,
            activation_code_lifetime_hours: 48,
            provisioning_method: "trusted_operator_cli",
            database_role: String(role.role_name ?? "unknown"),
          }),
        ],
      );

      await client.query("COMMIT");
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    }

    process.stdout.write(
      [
        "A replacement activation code was issued for the still-pending administrator.",
        "One-time administrator activation code (valid for 48 hours; displayed only once):",
        activationCode,
        "Give this code directly to the approved administrator. The previous unused code is now invalid.",
      ].join("\n") + "\n",
    );
  } finally {
    await client.end();
  }
}

main().catch((error: unknown) => {
  const message = error instanceof Error ? error.message : "Unknown activation-code issuance error.";
  process.stderr.write(`Administrator activation-code issuance failed: ${message}\n`);
  process.exitCode = 1;
});
