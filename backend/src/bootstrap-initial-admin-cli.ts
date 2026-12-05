import { Client } from "pg";
import { bootstrapInitialSchoolAdmin } from "./initial-admin-bootstrap.js";
import { generateAdminActivationCode, requireAdminActivationPepper } from "./admin-activation-code.js";

const CONFIRMATION = "CREATE_INITIAL_LION_OF_JUDAH_SCHOOL_ADMIN";

function requiredEnvironment(name: string): string {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`Missing required environment variable: ${name}`);
  return value;
}

async function main(): Promise<void> {
  const databaseUrl = requiredEnvironment("BOOTSTRAP_DATABASE_URL");
  const schoolName = requiredEnvironment("BOOTSTRAP_SCHOOL_NAME");
  const adminDisplayName = requiredEnvironment("BOOTSTRAP_ADMIN_DISPLAY_NAME");
  const supabaseUserId = requiredEnvironment("BOOTSTRAP_SUPABASE_USER_ID");
  const operatorReference = requiredEnvironment("BOOTSTRAP_OPERATOR_REFERENCE");
  const activationCode = generateAdminActivationCode();
  const activationCodePepper = requireAdminActivationPepper(
    requiredEnvironment("BOOTSTRAP_ADMIN_ACTIVATION_PEPPER"),
  );

  if (process.env.BOOTSTRAP_CONFIRMATION !== CONFIRMATION) {
    throw new Error(
      `Set BOOTSTRAP_CONFIRMATION=${CONFIRMATION} to confirm this one-time operation.`,
    );
  }

  if (
    process.env.BOOTSTRAP_DB_SSL === "false" &&
    process.env.NODE_ENV === "production"
  ) {
    throw new Error("TLS cannot be disabled for production bootstrap connections.");
  }

  const client = new Client({
    connectionString: databaseUrl,
    ssl: process.env.BOOTSTRAP_DB_SSL === "false"
      ? false
      : { rejectUnauthorized: true },
    connectionTimeoutMillis: 10_000,
    statement_timeout: 15_000,
  });

  await client.connect();
  try {
    const result = await bootstrapInitialSchoolAdmin(
      {
        query: async (statement, values) => {
          const response = await client.query(statement, values);
          return { rows: response.rows as Record<string, unknown>[] };
        },
      },
      { schoolName, adminDisplayName, supabaseUserId, operatorReference, activationCode, activationCodePepper, locale: "en-GH" },
    );

    process.stdout.write(
      [
        "Initial school administrator created in pending activation state.",
        `School ID: ${result.schoolId}`,
        `Admin account ID: ${result.adminUserId}`,
        `Membership ID: ${result.membershipId}`,
        "One-time administrator activation code (valid for 48 hours; displayed only once):",
        activationCode,
        "Give this code directly to the approved administrator. Do not commit it, email it to a group, or paste it into chat.",
        "The administrator must sign in using the same Supabase Auth account whose UID was supplied and enter this code on their first sign-in.",
      ].join("\n") + "\n",
    );
  } finally {
    await client.end();
  }
}

main().catch((error: unknown) => {
  const message = error instanceof Error ? error.message : "Unknown setup error.";
  process.stderr.write(`Initial administrator setup failed: ${message}\n`);
  process.exitCode = 1;
});
