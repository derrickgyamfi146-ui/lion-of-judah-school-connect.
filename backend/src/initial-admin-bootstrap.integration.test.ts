import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { Client } from "pg";
import test from "node:test";

const databaseUrl = process.env.BOOTSTRAP_TEST_DATABASE_URL;

test("trusted CLI provisions the first admin once and refuses a second run", {
  skip: !databaseUrl,
}, async () => {
  if (!databaseUrl) return;

  const runBootstrap = (confirmation: string) => spawnSync(
    process.execPath,
    ["--import", "tsx", "src/bootstrap-initial-admin-cli.ts"],
    {
      cwd: process.cwd(),
      encoding: "utf8",
      timeout: 20_000,
      env: {
        ...process.env,
        BOOTSTRAP_DATABASE_URL: databaseUrl,
        BOOTSTRAP_SCHOOL_NAME: "Synthetic Bootstrap Test School",
        BOOTSTRAP_ADMIN_DISPLAY_NAME: "Synthetic Approved Admin",
        BOOTSTRAP_FIREBASE_UID: "ci-synthetic-firebase-uid",
        BOOTSTRAP_OPERATOR_REFERENCE: "CI synthetic operator",
        BOOTSTRAP_CONFIRMATION: confirmation,
        BOOTSTRAP_DB_SSL: "false",
      },
    },
  );

  const successfulRun = runBootstrap("CREATE_INITIAL_LION_OF_JUDAH_SCHOOL_ADMIN");
  assert.equal(
    successfulRun.status,
    0,
    successfulRun.stderr || successfulRun.stdout || "Bootstrap CLI failed.",
  );

  const client = new Client({ connectionString: databaseUrl, ssl: false });
  await client.connect();
  try {
    const result = await client.query(
      `SELECT s.name AS school_name,
              ua.display_name AS admin_name,
              ua.identity_subject,
              ua.account_active,
              sm.role,
              sm.status,
              ae.action AS audit_action,
              ae.actor_user_id,
              ae.details
         FROM public.schools s
         JOIN public.school_memberships sm ON sm.school_id = s.id
         JOIN public.user_accounts ua ON ua.id = sm.user_id
         JOIN public.audit_events ae
           ON ae.school_id = s.id AND ae.entity_id = sm.id
        WHERE ua.identity_subject = $1`,
      ["ci-synthetic-firebase-uid"],
    );

    assert.equal(result.rows.length, 1);
    assert.equal(result.rows[0]?.school_name, "Synthetic Bootstrap Test School");
    assert.equal(result.rows[0]?.admin_name, "Synthetic Approved Admin");
    assert.equal(result.rows[0]?.account_active, true);
    assert.equal(result.rows[0]?.role, "school_admin");
    assert.equal(result.rows[0]?.status, "active");
    assert.equal(result.rows[0]?.audit_action, "initial_school_admin_bootstrapped");
    assert.equal(result.rows[0]?.actor_user_id, null);
    assert.equal(
      (result.rows[0]?.details as Record<string, unknown>).provisioning_method,
      "trusted_operator_cli",
    );
    assert.equal(
      (result.rows[0]?.details as Record<string, unknown>).operator_reference,
      "CI synthetic operator",
    );

    const beforeRetry = await client.query(
      "SELECT (SELECT count(*) FROM public.schools)::int AS schools, (SELECT count(*) FROM public.user_accounts)::int AS accounts, (SELECT count(*) FROM public.school_memberships)::int AS memberships",
    );

    const retry = runBootstrap("CREATE_INITIAL_LION_OF_JUDAH_SCHOOL_ADMIN");
    assert.notEqual(retry.status, 0);
    assert.match(retry.stderr, /only on an empty school database/);

    const afterRetry = await client.query(
      "SELECT (SELECT count(*) FROM public.schools)::int AS schools, (SELECT count(*) FROM public.user_accounts)::int AS accounts, (SELECT count(*) FROM public.school_memberships)::int AS memberships",
    );
    assert.deepEqual(afterRetry.rows[0], beforeRetry.rows[0]);
  } finally {
    await client.end();
  }
});
