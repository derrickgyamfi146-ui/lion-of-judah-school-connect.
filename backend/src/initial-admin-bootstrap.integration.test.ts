import { createHash } from "node:crypto";
import { hashAdminActivationCode } from "./admin-activation-code.js";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { Client } from "pg";
import test from "node:test";

const databaseUrl = process.env.BOOTSTRAP_TEST_DATABASE_URL;
const runtimeDatabaseUrl = process.env.READINESS_TEST_DATABASE_URL;
const testAdminActivationPepper = "ci-only-admin-activation-pepper-secret-32-bytes";

test("trusted CLI provisions and activates the first admin once, then refuses a second run", {
  skip: !databaseUrl || !runtimeDatabaseUrl,
}, async () => {
  if (!databaseUrl || !runtimeDatabaseUrl) return;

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
        BOOTSTRAP_SUPABASE_USER_ID: "30000000-0000-4000-8000-000000000001",
        BOOTSTRAP_OPERATOR_REFERENCE: "CI synthetic operator",
        BOOTSTRAP_ADMIN_ACTIVATION_PEPPER: testAdminActivationPepper,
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

  const activationCode = successfulRun.stdout.match(
    /One-time administrator activation code[^\n]*\n([0-9]{8})/,
  )?.[1];
  assert.ok(activationCode, "The bootstrap CLI must print its one-time activation code.");

  const client = new Client({ connectionString: databaseUrl, ssl: false });
  await client.connect();
  try {
    const result = await client.query(
`SELECT s.id::text AS school_id,
              ua.id::text AS admin_user_id,
              sm.id::text AS admin_membership_id,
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
      ["30000000-0000-4000-8000-000000000001"],
    );

    assert.equal(result.rows.length, 1);
    assert.equal(result.rows[0]?.school_name, "Synthetic Bootstrap Test School");
    assert.equal(result.rows[0]?.admin_name, "Synthetic Approved Admin");
    assert.equal(result.rows[0]?.account_active, true);
    assert.equal(result.rows[0]?.role, "school_admin");
    assert.equal(result.rows[0]?.status, "pending");
    assert.equal(result.rows[0]?.audit_action, "initial_school_admin_created_pending_activation");
    assert.equal(result.rows[0]?.actor_user_id, null);
    assert.equal(
      (result.rows[0]?.details as Record<string, unknown>).provisioning_method,
      "trusted_operator_cli",
    );
    assert.equal(
      (result.rows[0]?.details as Record<string, unknown>).operator_reference,
      "CI synthetic operator",
    );

    const storedCode = await client.query(
      `SELECT code_sha256, expires_at, redeemed_at
         FROM public.admin_activation_codes
        WHERE school_id = $1 AND user_id = $2 AND membership_id = $3`,
      [
        result.rows[0]?.school_id,
        result.rows[0]?.admin_user_id,
        result.rows[0]?.admin_membership_id,
      ],
    );
    assert.equal(storedCode.rows.length, 1);
    assert.equal(
      storedCode.rows[0]?.code_sha256,
      hashAdminActivationCode(activationCode!, testAdminActivationPepper),
    );
    assert.notEqual(storedCode.rows[0]?.code_sha256, activationCode);
    assert.equal(storedCode.rows[0]?.redeemed_at, null);
    assert.ok(new Date(String(storedCode.rows[0]?.expires_at)).getTime() > Date.now());

    const activationClient = new Client({
      connectionString: runtimeDatabaseUrl,
      ssl: false,
    });
    await activationClient.connect();
    try {
      // Exercise the exact database role used by the public API, not the
      // privileged schema-owner account used for bootstrap and inspection.
      await activationClient.query("SET ROLE school_app_api");

      const wrongIdentity = await activationClient.query(
        "SELECT public.redeem_initial_school_admin_activation($1, $2) AS activated",
        ["00000000-0000-4000-8000-000000000001", storedCode.rows[0]?.code_sha256],
      );
      assert.equal(wrongIdentity.rows[0]?.activated, false);

      const wrongCode = await activationClient.query(
        "SELECT public.redeem_initial_school_admin_activation($1, $2) AS activated",
        [
          result.rows[0]?.admin_user_id,
          hashAdminActivationCode("87654321", testAdminActivationPepper),
        ],
      );
      assert.equal(wrongCode.rows[0]?.activated, false);

      const activated = await activationClient.query(
        "SELECT public.redeem_initial_school_admin_activation($1, $2) AS activated",
        [result.rows[0]?.admin_user_id, storedCode.rows[0]?.code_sha256],
      );
      assert.equal(activated.rows[0]?.activated, true);

      const secondRedemption = await activationClient.query(
        "SELECT public.redeem_initial_school_admin_activation($1, $2) AS activated",
        [result.rows[0]?.admin_user_id, storedCode.rows[0]?.code_sha256],
      );
      assert.equal(secondRedemption.rows[0]?.activated, false);
    } finally {
      await activationClient.end();
    }

    const afterActivation = await client.query(
      `SELECT sm.status, ac.redeemed_at,
              ae.action AS activation_audit_action
         FROM public.school_memberships sm
         JOIN public.admin_activation_codes ac
           ON ac.school_id = sm.school_id AND ac.membership_id = sm.id
         JOIN public.audit_events ae
           ON ae.school_id = sm.school_id
          AND ae.entity_id = sm.id
          AND ae.action = 'initial_school_admin_activation_redeemed'
        WHERE sm.school_id = $1 AND sm.user_id = $2`,
      [result.rows[0]?.school_id, result.rows[0]?.admin_user_id],
    );
    assert.equal(afterActivation.rows.length, 1);
    assert.equal(afterActivation.rows[0]?.status, "active");
    assert.ok(afterActivation.rows[0]?.redeemed_at);
    assert.equal(
      afterActivation.rows[0]?.activation_audit_action,
      "initial_school_admin_activation_redeemed",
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
          PROVISION_SUPABASE_USER_ID: "30000000-0000-4000-8000-000000000002",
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
      [schoolId, "30000000-0000-4000-8000-000000000002"],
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
      PROVISION_SUPABASE_USER_ID: "30000000-0000-4000-8000-000000000003",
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
      [schoolId, "30000000-0000-4000-8000-000000000003"],
    );
    assert.equal(guardian.rows.length, 1);
    assert.equal(guardian.rows[0]?.role, "guardian");
    const forbiddenAdmin = runMemberProvisioning({ PROVISION_ROLE: "school_admin" });
    assert.notEqual(forbiddenAdmin.status, 0);
    assert.match(forbiddenAdmin.stderr, /must be teacher, guardian, or staff/);

    // Exercise the real invitation SQL through the restricted runtime role.
    // The school administrator can issue a code; the invitee's verified
    // Supabase Auth subject can redeem it without an existing user_accounts row.
    const invitationAdminUserId = String(result.rows[0]?.admin_user_id ?? "");
    const invitationRuntime = new Client({
      connectionString: runtimeDatabaseUrl,
      ssl: false,
    });
    await invitationRuntime.connect();
    let invitationId = "";
    let invitationCodeHash = "";
    try {
      await invitationRuntime.query("BEGIN");
      await invitationRuntime.query("SET LOCAL ROLE school_app_api");
      await invitationRuntime.query(
        "SELECT set_config('app.user_id', $1, true)",
        [invitationAdminUserId],
      );
      const inviteCode = "synthetic invitation only - never used in production";
      invitationCodeHash = createHash("sha256").update(inviteCode, "utf8").digest("hex");
      const issued = await invitationRuntime.query(
        "SELECT invitation_id::text AS id FROM public.issue_school_member_invitation($1, $2, $3, $4, $5, $6)",
        [
          schoolId,
          invitationAdminUserId,
          "Synthetic Invited Guardian",
          "guardian",
          null,
          invitationCodeHash,
        ],
      );
      invitationId = String(issued.rows[0]?.id ?? "");
      assert.match(invitationId, /^[0-9a-f-]{36}$/i);
      await invitationRuntime.query("COMMIT");
    } catch (error) {
      await invitationRuntime.query("ROLLBACK");
      throw error;
    } finally {
      await invitationRuntime.end();
    }

    const storedInvitation = await client.query(
      `SELECT code_sha256, expires_at, accepted_at, revoked_at
         FROM public.school_member_invitations WHERE id = $1`,
      [invitationId],
    );
    assert.equal(storedInvitation.rows.length, 1);
    assert.equal(storedInvitation.rows[0]?.code_sha256, invitationCodeHash);
    assert.notEqual(storedInvitation.rows[0]?.code_sha256, "synthetic invitation only - never used in production");
    assert.equal(storedInvitation.rows[0]?.accepted_at, null);
    assert.equal(storedInvitation.rows[0]?.revoked_at, null);
    assert.ok(new Date(String(storedInvitation.rows[0]?.expires_at)).getTime() > Date.now());

    const redemptionRuntime = new Client({
      connectionString: runtimeDatabaseUrl,
      ssl: false,
    });
    await redemptionRuntime.connect();
    try {
      await redemptionRuntime.query("BEGIN");
      await redemptionRuntime.query("SET LOCAL ROLE school_app_api");
      const accepted = await redemptionRuntime.query(
        "SELECT public.redeem_school_member_invitation($1, $2) AS accepted",
        ["30000000-0000-4000-8000-000000000004", invitationCodeHash],
      );
      assert.equal(accepted.rows[0]?.accepted, true);
      const duplicate = await redemptionRuntime.query(
        "SELECT public.redeem_school_member_invitation($1, $2) AS accepted",
        ["30000000-0000-4000-8000-000000000004", invitationCodeHash],
      );
      assert.equal(duplicate.rows[0]?.accepted, false);
      await redemptionRuntime.query("COMMIT");
    } catch (error) {
      await redemptionRuntime.query("ROLLBACK");
      throw error;
    } finally {
      await redemptionRuntime.end();
    }

    const invitationMembership = await client.query(
      `SELECT ua.identity_subject, ua.display_name, sm.role, sm.status,
              i.accepted_at, i.accepted_user_id,
              ae.action AS audit_action
         FROM public.school_member_invitations i
         JOIN public.user_accounts ua ON ua.id = i.accepted_user_id
         JOIN public.school_memberships sm
           ON sm.school_id = i.school_id AND sm.user_id = i.accepted_user_id
         JOIN public.audit_events ae
           ON ae.school_id = sm.school_id AND ae.entity_id = sm.id
        WHERE i.id = $1 AND ae.action = 'school_member_invitation_accepted'`,
      [invitationId],
    );
    assert.equal(invitationMembership.rows.length, 1);
    assert.equal(invitationMembership.rows[0]?.identity_subject, "30000000-0000-4000-8000-000000000004");
    assert.equal(invitationMembership.rows[0]?.display_name, "Synthetic Invited Guardian");
    assert.equal(invitationMembership.rows[0]?.role, "guardian");
    assert.equal(invitationMembership.rows[0]?.status, "active");
    assert.ok(invitationMembership.rows[0]?.accepted_at);
    assert.equal(invitationMembership.rows[0]?.audit_action, "school_member_invitation_accepted");
  } finally {
    await client.end();
  }
});
