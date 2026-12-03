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
      `SELECT s.id::text AS school_id,
              s.name AS school_name,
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

    const schoolId = String(result.rows[0]?.school_id ?? "");
    assert.match(schoolId, /^[0-9a-f-]{36}$/i);

    const runMemberProvisioning = (overrides: Record<string, string> = {}) => spawnSync(
      process.execPath,
      ["--import", "tsx", "src/provision-school-member-cli.ts"],
      {
        cwd: process.cwd(),
        encoding: "utf8",
        timeout: 20_000,
        env: {
          ...process.env,
          PROVISION_DATABASE_URL: databaseUrl,
          PROVISION_SCHOOL_ID: schoolId,
          PROVISION_FIREBASE_UID: "ci-synthetic-teacher-uid",
          PROVISION_DISPLAY_NAME: "Synthetic Teacher",
          PROVISION_ROLE: "teacher",
          PROVISION_STAFF_NUMBER: "CI-TEACHER-001",
          PROVISION_SCHOOL_APPROVAL_REFERENCE: "CI approved request PROV-001",
          PROVISION_OPERATOR_REFERENCE: "CI trusted synthetic operator",
          PROVISION_CONFIRMATION: "PROVISION_LION_OF_JUDAH_SCHOOL_MEMBER",
          PROVISION_DB_SSL: "false",
          ...overrides,
        },
      },
    );

    const teacherProvision = runMemberProvisioning();
    assert.equal(
      teacherProvision.status,
      0,
      teacherProvision.stderr || teacherProvision.stdout || "Teacher provisioning CLI failed.",
    );
    const teacher = await client.query(
      `SELECT ua.identity_subject, ua.display_name, ua.account_active,
              sm.role, sm.status, sp.staff_number,
              ae.action AS audit_action, ae.actor_user_id, ae.details
         FROM public.user_accounts ua
         JOIN public.school_memberships sm ON sm.user_id = ua.id
         JOIN public.staff_profiles sp ON sp.school_id = sm.school_id AND sp.user_id = sm.user_id
         JOIN public.audit_events ae ON ae.school_id = sm.school_id AND ae.entity_id = sm.id
        WHERE sm.school_id = $1 AND ua.identity_subject = $2`,
      [schoolId, "ci-synthetic-teacher-uid"],
    );
    assert.equal(teacher.rows.length, 1);
    assert.equal(teacher.rows[0]?.role, "teacher");
    assert.equal(teacher.rows[0]?.status, "active");
    assert.equal(teacher.rows[0]?.staff_number, "CI-TEACHER-001");
    assert.equal(teacher.rows[0]?.audit_action, "school_member_provisioned");
    assert.equal(teacher.rows[0]?.actor_user_id, null);
    assert.equal((teacher.rows[0]?.details as Record<string, unknown>).school_approval_reference, "CI approved request PROV-001");

    const teacherRetry = runMemberProvisioning();
    assert.equal(teacherRetry.status, 0, teacherRetry.stderr || "Idempotent teacher retry failed.");
    assert.match(teacherRetry.stdout, /already exists/);

    const guardianProvision = runMemberProvisioning({
      PROVISION_FIREBASE_UID: "ci-synthetic-guardian-uid",
      PROVISION_DISPLAY_NAME: "Synthetic Guardian",
      PROVISION_ROLE: "guardian",
      PROVISION_STAFF_NUMBER: "",
      PROVISION_SCHOOL_APPROVAL_REFERENCE: "CI approved request PROV-002",
    });
    assert.equal(
      guardianProvision.status,
      0,
      guardianProvision.stderr || guardianProvision.stdout || "Guardian provisioning CLI failed.",
    );
    const guardian = await client.query(
      `SELECT ua.identity_subject, sm.role
         FROM public.user_accounts ua
         JOIN public.school_memberships sm ON sm.user_id = ua.id
        WHERE sm.school_id = $1 AND ua.identity_subject = $2`,
      [schoolId, "ci-synthetic-guardian-uid"],
    );
    assert.equal(guardian.rows.length, 1);
    assert.equal(guardian.rows[0]?.role, "guardian");
    const guardianLinks = await client.query(
      `SELECT count(*)::int AS count
         FROM public.guardian_student_links gl
         JOIN public.school_memberships sm
           ON sm.school_id = gl.school_id AND sm.user_id = gl.guardian_user_id
        WHERE sm.school_id = $1 AND sm.user_id = (
          SELECT id FROM public.user_accounts WHERE identity_subject = $2
        )`,
      [schoolId, "ci-synthetic-guardian-uid"],
    );
    assert.equal(guardianLinks.rows[0]?.count, 0);

    const forbiddenAdmin = runMemberProvisioning({ PROVISION_ROLE: "school_admin" });
    assert.notEqual(forbiddenAdmin.status, 0);
    assert.match(forbiddenAdmin.stderr, /must be teacher, guardian, or staff/);
  } finally {
    await client.end();
  }
});
