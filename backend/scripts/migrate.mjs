import { readdir, readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { Client } from "pg";

const LOCK_NAME = "lion-of-judah-school-connect/schema-migrations/v1";

export function stripTransactionEnvelope(sql, filename = "migration") {
  const lines = sql.replace(/^\uFEFF/, "").split(/\r?\n/);
  const beginLines = [];
  const commitLines = [];

  for (let index = 0; index < lines.length; index += 1) {
    const trimmed = lines[index].trim();
    if (/^BEGIN;$/i.test(trimmed)) beginLines.push(index);
    if (/^COMMIT;$/i.test(trimmed)) commitLines.push(index);
  }

  if (beginLines.length !== 1 || commitLines.length !== 1 ||
      beginLines[0] >= commitLines[0]) {
    throw new Error(
      `${filename} must contain exactly one outer BEGIN; and COMMIT; wrapper.`,
    );
  }

  const body = lines.filter((_, index) =>
    index !== beginLines[0] && index !== commitLines[0],
  ).join("\n").trim();

  const executableBody = body
    .replace(/--[^\r\n]*/g, "")
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .trim();
  if (!executableBody) {
    throw new Error(`${filename} contains no SQL statements.`);
  }
  return body;
}

export async function listMigrations(directory) {
  const names = (await readdir(directory))
    .filter((name) => /^\d{4}_[a-z0-9_-]+\.sql$/i.test(name))
    .sort((left, right) => left.localeCompare(right));

  if (names.length === 0) {
    throw new Error(`No numbered SQL migrations found in ${directory}.`);
  }

  const seenPrefixes = new Set();
  for (const name of names) {
    const prefix = name.slice(0, 4);
    if (seenPrefixes.has(prefix)) {
      throw new Error(`Duplicate migration number ${prefix}.`);
    }
    seenPrefixes.add(prefix);
    const expected = String(seenPrefixes.size).padStart(4, "0");
    if (prefix !== expected) {
      throw new Error(
        `Migration sequence has a gap: expected ${expected}, found ${prefix}.`,
      );
    }
  }
  return names;
}

export async function applyMigrations(client, directory) {
  await client.query("SELECT pg_advisory_lock(hashtext($1)::bigint)", [LOCK_NAME]);
  try {
    const state = await client.query(
      "SELECT to_regclass('public.schools') AS schools, " +
      "to_regclass('public.schema_migrations') AS ledger",
    );
    const hasSchools = state.rows[0]?.schools != null;
    const hasLedger = state.rows[0]?.ledger != null;

    // Never replay the initial schema on a database that already contains
    // school data but has no migration history. Require an explicit DBA review.
    if (hasSchools && !hasLedger) {
      throw new Error(
        "Existing public.schools table found without public.schema_migrations. " +
        "Refusing to guess which migrations were applied; baseline this database only after a DBA review.",
      );
    }

    await client.query(`
      CREATE TABLE IF NOT EXISTS public.schema_migrations (
        version text PRIMARY KEY,
        applied_at timestamptz NOT NULL DEFAULT now()
      )
    `);
    await client.query("REVOKE ALL ON public.schema_migrations FROM PUBLIC");

    const migrations = await listMigrations(directory);
    const recorded = await client.query(
      "SELECT version FROM public.schema_migrations ORDER BY version",
    );
    const applied = new Set(recorded.rows.map((row) => String(row.version)));
    const available = new Set(migrations);

    for (const version of applied) {
      if (!available.has(version)) {
        throw new Error(
          `Database records migration ${version}, but that file is missing from this release.`,
        );
      }
    }

    for (const filename of migrations) {
      if (applied.has(filename)) {
        process.stdout.write(`Already applied: ${filename}\n`);
        continue;
      }

      const source = await readFile(resolve(directory, filename), "utf8");
      const sql = stripTransactionEnvelope(source, filename);

      await client.query("BEGIN");
      try {
        await client.query(sql);
        await client.query(
          "INSERT INTO public.schema_migrations(version) VALUES ($1)",
          [filename],
        );
        await client.query("COMMIT");
      } catch (error) {
        await client.query("ROLLBACK");
        throw new Error(`Migration ${filename} failed and was rolled back.`, {
          cause: error,
        });
      }
      process.stdout.write(`Applied: ${filename}\n`);
    }
  } finally {
    await client.query("SELECT pg_advisory_unlock(hashtext($1)::bigint)", [LOCK_NAME]);
  }
}

async function main() {
  const connectionString = process.env.MIGRATION_DATABASE_URL;
  if (!connectionString) {
    throw new Error(
      "MIGRATION_DATABASE_URL is required. Use a database-owner connection for migrations; never reuse it as the mobile/API credential.",
    );
  }

  const directory = resolve(process.env.DB_MIGRATIONS_DIR ?? "db/migrations");
  const client = new Client({
    connectionString,
    ssl: process.env.MIGRATION_DB_SSL === "false"
      ? false
      : { rejectUnauthorized: true },
    application_name: "lion-school-connect-migrator",
  });

  try {
    await client.connect();
    await applyMigrations(client, directory);
    process.stdout.write("Database migrations are up to date.\n");
  } finally {
    await client.end();
  }
}

const invokedPath = process.argv[1] ? resolve(process.argv[1]) : "";
if (invokedPath && invokedPath === resolve(new URL(import.meta.url).pathname)) {
  main().catch((error) => {
    process.stderr.write(
      `Migration runner stopped: ${error instanceof Error ? error.message : "unknown error"}\n`,
    );
    process.exitCode = 1;
  });
}
