import { Client } from "pg";
import { provisionSchoolMember, type SchoolMemberRole } from "./school-member-provisioning.js";

const CONFIRMATION = "PROVISION_LION_OF_JUDAH_SCHOOL_MEMBER";
const ALLOWED_ROLES: readonly SchoolMemberRole[] = ["teacher", "guardian", "staff"];

function requiredEnvironment(name: string): string {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`Missing required environment variable: ${name}`);
  return value;
}

async function main(): Promise<void> {
  const databaseUrl = requiredEnvironment("PROVISION_DATABASE_URL");
  const schoolId = requiredEnvironment("PROVISION_SCHOOL_ID");
  const supabaseUserId = requiredEnvironment("PROVISION_SUPABASE_USER_ID");
  const displayName = requiredEnvironment("PROVISION_DISPLAY_NAME");
  const roleValue = requiredEnvironment("PROVISION_ROLE");
  const schoolApprovalReference = requiredEnvironment("PROVISION_SCHOOL_APPROVAL_REFERENCE");
  const operatorReference = requiredEnvironment("PROVISION_OPERATOR_REFERENCE");
  const staffNumber = process.env.PROVISION_STAFF_NUMBER?.trim();

  if (!ALLOWED_ROLES.includes(roleValue as SchoolMemberRole)) {
    throw new Error("PROVISION_ROLE must be teacher, guardian, or staff. This command cannot grant school_admin or student.");
  }
  if (process.env.PROVISION_CONFIRMATION !== CONFIRMATION) {
    throw new Error(`Set PROVISION_CONFIRMATION=${CONFIRMATION} to confirm this operation.`);
  }
  if (process.env.PROVISION_DB_SSL === "false" && process.env.NODE_ENV === "production") {
    throw new Error("TLS cannot be disabled for production provisioning connections.");
  }

  const client = new Client({
    connectionString: databaseUrl,
    ssl: process.env.PROVISION_DB_SSL === "false" ? false : { rejectUnauthorized: true },
    connectionTimeoutMillis: 10_000,
    statement_timeout: 15_000,
  });

  await client.connect();
  try {
    const result = await provisionSchoolMember(
      {
        query: async (statement, values) => {
          const response = await client.query(statement, values);
          return { rows: response.rows as Record<string, unknown>[] };
        },
      },
      {
        schoolId,
        supabaseUserId,
        displayName,
        role: roleValue as SchoolMemberRole,
        schoolApprovalReference,
        operatorReference,
        ...(staffNumber ? { staffNumber } : {}),
      },
    );

    process.stdout.write(
      [
        result.alreadyProvisioned
          ? "This school membership already exists. No changes were made."
          : "School membership provisioned successfully.",
        `School ID: ${result.schoolId}`,
        `Account ID: ${result.userId}`,
        `Membership ID: ${result.membershipId}`,
        `Role: ${result.role}`,
        result.staffProfileCreated ? "Staff profile: created" : "Staff profile: not applicable",
        "The Supabase Auth account must already exist; this command does not create or send credentials.",
        result.role === "guardian"
          ? "No child link was created or verified. A school administrator must verify each guardian-child relationship separately."
          : result.role === "teacher"
            ? "No class or subject assignment was created. A school administrator must assign teaching responsibilities separately."
            : "This role does not grant school-admin permissions.",
      ].join("\n") + "\n",
    );
  } finally {
    await client.end();
  }
}

main().catch((error: unknown) => {
  const message = error instanceof Error ? error.message : "Unknown provisioning error.";
  process.stderr.write(`School member provisioning failed: ${message}\n`);
  process.exitCode = 1;
});
