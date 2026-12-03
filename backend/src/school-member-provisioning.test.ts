import assert from "node:assert/strict";
import test from "node:test";
import {
  provisionSchoolMember,
  validateProvisionSchoolMemberInput,
  type ProvisionDatabase,
  type ProvisionSchoolMemberInput,
} from "./school-member-provisioning.js";

const baseInput: ProvisionSchoolMemberInput = {
  schoolId: "10000000-0000-4000-8000-000000000001",
  displayName: "Synthetic Teacher",
  firebaseUid: "synthetic-teacher-firebase-uid",
  role: "teacher",
  authorizedAdminFirebaseUid: "synthetic-admin-firebase-uid",
  operatorReference: "Synthetic admin-approved request",
  staffNumber: "CI-TEACHER-001",
};

class FakeDatabase implements ProvisionDatabase {
  readonly statements: Array<{ statement: string; values: unknown[] }> = [];

  constructor(
    private readonly options: {
      runtimeRole?: boolean;
      ownsTables?: boolean;
      authorizerActive?: boolean;
      account?: Record<string, unknown> | null;
      membership?: Record<string, unknown> | null;
      staffNumber?: string | null;
    } = {},
  ) {}

  async query(
    statement: string,
    values: unknown[] = [],
  ): Promise<{ rows: Record<string, unknown>[] }> {
    this.statements.push({ statement, values });

    if (statement.includes("SELECT current_user AS role_name")) {
      return { rows: [{
        role_name: "trusted_operator",
        is_runtime_api_role: this.options.runtimeRole ?? false,
        owns_provisioning_tables: this.options.ownsTables ?? true,
      }] };
    }
    if (statement.includes("FROM public.schools s")) {
      return this.options.authorizerActive === false
        ? { rows: [] }
        : { rows: [{
            school_id: baseInput.schoolId,
            actor_user_id: "admin-user-id",
            actor_membership_id: "admin-membership-id",
          }] };
    }
    if (statement.includes("FROM public.user_accounts") && statement.includes("WHERE identity_subject")) {
      return { rows: this.options.account ? [this.options.account] : [] };
    }
    if (statement.includes("FROM public.school_memberships") && statement.includes("WHERE school_id")) {
      return { rows: this.options.membership ? [this.options.membership] : [] };
    }
    if (statement.includes("FROM public.staff_profiles")) {
      return { rows: this.options.staffNumber ? [{ staff_number: this.options.staffNumber }] : [] };
    }
    if (statement.includes("INSERT INTO public.user_accounts")) {
      return { rows: [{ id: "new-user-id" }] };
    }
    if (statement.includes("INSERT INTO public.school_memberships")) {
      return { rows: [{ id: "new-membership-id" }] };
    }
    return { rows: [] };
  }
}

test("normalizes valid provisioning input", () => {
  assert.deepEqual(validateProvisionSchoolMemberInput({
    ...baseInput,
    schoolId: "  10000000-0000-4000-8000-000000000001  ",
    displayName: "  Synthetic Teacher  ",
    staffNumber: "  CI-TEACHER-001  ",
  }), {
    ...baseInput,
    displayName: "Synthetic Teacher",
    staffNumber: "CI-TEACHER-001",
  });
});

test("forbids school-admin and student membership grants", () => {
  assert.throws(
    () => validateProvisionSchoolMemberInput({ ...baseInput, role: "school_admin" as "teacher" }),
    /Only teacher, guardian, or staff/,
  );
  assert.throws(
    () => validateProvisionSchoolMemberInput({ ...baseInput, role: "student" as "teacher" }),
    /Only teacher, guardian, or staff/,
  );
});

test("requires a staff number for teachers and staff but not guardians", () => {
  assert.throws(
    () => validateProvisionSchoolMemberInput({ ...baseInput, staffNumber: undefined }),
    /staff number is required/,
  );
  assert.deepEqual(
    validateProvisionSchoolMemberInput({
      ...baseInput,
      role: "guardian",
      staffNumber: undefined,
    }).role,
    "guardian",
  );
  assert.throws(
    () => validateProvisionSchoolMemberInput({ ...baseInput, role: "guardian", staffNumber: "STAFF-1" }),
    /must not be assigned a staff number/,
  );
});

test("rejects invalid UUIDs, control characters, and self-provisioning", () => {
  assert.throws(() => validateProvisionSchoolMemberInput({ ...baseInput, schoolId: "not-a-uuid" }), /UUID/);
  assert.throws(
    () => validateProvisionSchoolMemberInput({ ...baseInput, firebaseUid: "target\nuid" }),
    /Firebase UID/,
  );
  assert.throws(
    () => validateProvisionSchoolMemberInput({
      ...baseInput,
      authorizedAdminFirebaseUid: baseInput.firebaseUid,
    }),
    /must be different accounts/,
  );
});

test("creates a teacher account, active membership, staff profile, and admin-attributed audit in one transaction", async () => {
  const db = new FakeDatabase();
  const result = await provisionSchoolMember(db, baseInput);
  assert.deepEqual(result, {
    schoolId: baseInput.schoolId,
    userId: "new-user-id",
    membershipId: "new-membership-id",
    role: "teacher",
    staffProfileCreated: true,
    alreadyProvisioned: false,
  });
  assert.equal(db.statements[0]?.statement, "BEGIN");
  assert.equal(db.statements.at(-1)?.statement, "COMMIT");

  const sql = db.statements.map((entry) => entry.statement).join("\n");
  assert.match(sql, /pg_advisory_xact_lock/);
  assert.match(sql, /sm\.role = 'school_admin'/);
  assert.match(sql, /INSERT INTO public\.user_accounts/);
  assert.match(sql, /INSERT INTO public\.school_memberships/);
  assert.match(sql, /INSERT INTO public\.staff_profiles/);
  assert.match(sql, /school_member_provisioned/);

  const audit = db.statements.find((entry) => entry.statement.includes("school_member_provisioned"));
  assert.equal(audit?.values[1], "admin-user-id");
  const details = JSON.parse(String(audit?.values[3])) as Record<string, unknown>;
  assert.equal(details.operator_reference, baseInput.operatorReference);
  assert.equal(details.authorized_by_membership_id, "admin-membership-id");
  assert.equal(details.role, "teacher");
});

test("creates a guardian membership without creating or verifying a child link", async () => {
  const db = new FakeDatabase();
  const result = await provisionSchoolMember(db, {
    ...baseInput,
    displayName: "Synthetic Guardian",
    firebaseUid: "synthetic-guardian-firebase-uid",
    role: "guardian",
    staffNumber: undefined,
  });
  assert.equal(result.role, "guardian");
  assert.equal(result.staffProfileCreated, false);
  const sql = db.statements.map((entry) => entry.statement).join("\n");
  assert.doesNotMatch(sql, /INSERT INTO public\.guardian_student_links/);
  assert.doesNotMatch(sql, /INSERT INTO public\.staff_profiles/);
});

test("makes a matching existing active membership safe to retry without new audit rows", async () => {
  const db = new FakeDatabase({
    account: {
      id: "existing-user-id",
      display_name: baseInput.displayName,
      account_active: true,
    },
    membership: {
      id: "existing-membership-id",
      role: "teacher",
      status: "active",
    },
    staffNumber: baseInput.staffNumber,
  });
  const result = await provisionSchoolMember(db, baseInput);
  assert.equal(result.alreadyProvisioned, true);
  assert.equal(result.userId, "existing-user-id");
  assert.equal(result.membershipId, "existing-membership-id");
  assert.equal(result.staffProfileCreated, false);
  assert.equal(db.statements.at(-1)?.statement, "COMMIT");
  assert.equal(
    db.statements.some((entry) => entry.statement.includes("school_member_provisioned")),
    false,
  );
});

test("rejects the runtime API role and a connection without ownership of all required tables", async () => {
  for (const options of [{ runtimeRole: true }, { ownsTables: false }]) {
    const db = new FakeDatabase(options);
    await assert.rejects(() => provisionSchoolMember(db, baseInput));
    assert.equal(db.statements.at(-1)?.statement, "ROLLBACK");
    assert.equal(
      db.statements.some((entry) => entry.statement.includes("INSERT INTO public.school_memberships")),
      false,
    );
  }
});

test("requires an active school administrator to authorize provisioning", async () => {
  const db = new FakeDatabase({ authorizerActive: false });
  await assert.rejects(
    () => provisionSchoolMember(db, baseInput),
    /active school administrator/,
  );
  assert.equal(db.statements.at(-1)?.statement, "ROLLBACK");
  assert.equal(
    db.statements.some((entry) => entry.statement.includes("INSERT INTO public.school_memberships")),
    false,
  );
});

test("does not reactivate disabled identities or rename existing accounts", async () => {
  const disabled = new FakeDatabase({
    account: { id: "existing-user-id", display_name: baseInput.displayName, account_active: false },
  });
  await assert.rejects(() => provisionSchoolMember(disabled, baseInput), /disabled account/);

  const changedName = new FakeDatabase({
    account: { id: "existing-user-id", display_name: "Different Account Name", account_active: true },
  });
  await assert.rejects(() => provisionSchoolMember(changedName, baseInput), /different display name/);
});

test("does not change a conflicting, suspended, or revoked membership", async () => {
  for (const membership of [
    { id: "existing-membership", role: "staff", status: "active" },
    { id: "existing-membership", role: "teacher", status: "suspended" },
    { id: "existing-membership", role: "teacher", status: "revoked" },
  ]) {
    const db = new FakeDatabase({
      account: { id: "existing-user-id", display_name: baseInput.displayName, account_active: true },
      membership,
    });
    await assert.rejects(() => provisionSchoolMember(db, baseInput), /different, suspended, or revoked/);
    assert.equal(db.statements.at(-1)?.statement, "ROLLBACK");
  }
});

test("refuses to treat a matching membership with a different staff number as an idempotent retry", async () => {
  const db = new FakeDatabase({
    account: { id: "existing-user-id", display_name: baseInput.displayName, account_active: true },
    membership: { id: "existing-membership-id", role: "teacher", status: "active" },
    staffNumber: "OTHER-STAFF-NUMBER",
  });
  await assert.rejects(() => provisionSchoolMember(db, baseInput), /staff profile does not match/);
});
