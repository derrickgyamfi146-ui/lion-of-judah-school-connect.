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
  supabaseUserId: "20000000-0000-4000-8000-000000000001",
  role: "teacher",
  schoolApprovalReference: "Synthetic approval record CI-001",
  operatorReference: "Synthetic operator CI",
  staffNumber: "CI-TEACHER-001",
};

class FakeDatabase implements ProvisionDatabase {
  readonly statements: Array<{ statement: string; values: unknown[] }> = [];

  constructor(
    private readonly options: {
      runtimeRole?: boolean;
      ownsTables?: boolean;
      activeSchool?: boolean;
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
    if (statement.includes("SELECT pg_has_role(current_user")) {
      return { rows: [{
        is_runtime_api_role: this.options.runtimeRole ?? false,
        owns_provisioning_tables: this.options.ownsTables ?? true,
      }] };
    }
    if (statement.includes("FROM public.schools") && statement.includes("status = 'active'")) {
      return this.options.activeSchool === false ? { rows: [] } : { rows: [{ id: baseInput.schoolId }] };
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
  const { staffNumber: _staffNumber, ...withoutStaffNumber } = baseInput;
  assert.throws(
    () => validateProvisionSchoolMemberInput(withoutStaffNumber),
    /staff number is required/,
  );
  assert.equal(validateProvisionSchoolMemberInput({
    ...withoutStaffNumber, role: "guardian",
  }).role, "guardian");
  assert.throws(
    () => validateProvisionSchoolMemberInput({ ...baseInput, role: "guardian", staffNumber: "STAFF-1" }),
    /must not be assigned a staff number/,
  );
});

test("rejects invalid UUIDs and control characters", () => {
  assert.throws(() => validateProvisionSchoolMemberInput({ ...baseInput, schoolId: "not-a-uuid" }), /UUID/);
  assert.throws(
    () => validateProvisionSchoolMemberInput({ ...baseInput, supabaseUserId: "target\nuid" }),
    /Supabase user ID/,
  );
  assert.throws(
    () => validateProvisionSchoolMemberInput({ ...baseInput, schoolApprovalReference: " " }),
    /School approval reference/,
  );
});

test("creates teacher membership, staff profile and audit in one transaction", async () => {
  const db = new FakeDatabase();
  const result = await provisionSchoolMember(db, baseInput);
  assert.deepEqual(result, {
    schoolId: baseInput.schoolId, userId: "new-user-id",
    membershipId: "new-membership-id", role: "teacher",
    staffProfileCreated: true, alreadyProvisioned: false,
  });
  assert.equal(db.statements[0]?.statement, "BEGIN");
  assert.equal(db.statements.at(-1)?.statement, "COMMIT");
  const sql = db.statements.map(entry => entry.statement).join("\n");
  assert.match(sql, /pg_advisory_xact_lock/);
  assert.match(sql, /INSERT INTO public\.user_accounts/);
  assert.match(sql, /INSERT INTO public\.school_memberships/);
  assert.match(sql, /INSERT INTO public\.staff_profiles/);
  assert.match(sql, /school_member_provisioned/);
  const audit = db.statements.find(entry => entry.statement.includes("school_member_provisioned"));
  assert.equal(audit?.values[1], "new-membership-id");
  const details = JSON.parse(String(audit?.values[2])) as Record<string, unknown>;
  assert.equal(details.operator_reference, baseInput.operatorReference);
  assert.equal(details.school_approval_reference, baseInput.schoolApprovalReference);
  assert.equal(details.role, "teacher");
});

test("creates guardian membership without creating or verifying child link", async () => {
  const db = new FakeDatabase();
  const { staffNumber: _staffNumber, ...withoutStaffNumber } = baseInput;
  const result = await provisionSchoolMember(db, {
    ...withoutStaffNumber,
    displayName: "Synthetic Guardian",
    supabaseUserId: "20000000-0000-4000-8000-000000000002",
    role: "guardian",
  });
  assert.equal(result.role, "guardian");
  assert.equal(result.staffProfileCreated, false);
  const sql = db.statements.map(entry => entry.statement).join("\n");
  assert.doesNotMatch(sql, /INSERT INTO public\.guardian_student_links/);
  assert.doesNotMatch(sql, /INSERT INTO public\.staff_profiles/);
});

test("safe matching retry makes no new writes", async () => {
  const db = new FakeDatabase({
    account: { id: "existing-user-id", display_name: baseInput.displayName, account_active: true },
    membership: { id: "existing-membership-id", role: "teacher", status: "active" },
    staffNumber: baseInput.staffNumber ?? null,
  });
  const result = await provisionSchoolMember(db, baseInput);
  assert.equal(result.alreadyProvisioned, true);
  assert.equal(result.userId, "existing-user-id");
  assert.equal(result.membershipId, "existing-membership-id");
  assert.equal(db.statements.at(-1)?.statement, "COMMIT");
  assert.equal(db.statements.some(entry => entry.statement.includes("school_member_provisioned")), false);
});

test("rejects runtime API role, missing table ownership and inactive school", async () => {
  for (const options of [{ runtimeRole: true }, { ownsTables: false }, { activeSchool: false }]) {
    const db = new FakeDatabase(options);
    await assert.rejects(() => provisionSchoolMember(db, baseInput));
    assert.equal(db.statements.at(-1)?.statement, "ROLLBACK");
    assert.equal(db.statements.some(entry => entry.statement.includes("INSERT INTO public.school_memberships")), false);
  }
});

test("does not reactivate disabled identities or rename existing accounts", async () => {
  const disabled = new FakeDatabase({
    account: { id: "existing-user-id", display_name: baseInput.displayName, account_active: false },
  });
  await assert.rejects(() => provisionSchoolMember(disabled, baseInput), /disabled account/);
  const changedName = new FakeDatabase({
    account: { id: "existing-user-id", display_name: "Different Name", account_active: true },
  });
  await assert.rejects(() => provisionSchoolMember(changedName, baseInput), /different display name/);
});

test("does not change conflicting, suspended or revoked memberships", async () => {
  for (const membership of [
    { id: "id", role: "staff", status: "active" },
    { id: "id", role: "teacher", status: "suspended" },
    { id: "id", role: "teacher", status: "revoked" },
  ]) {
    const db = new FakeDatabase({
      account: { id: "user-id", display_name: baseInput.displayName, account_active: true },
      membership,
    });
    await assert.rejects(() => provisionSchoolMember(db, baseInput), /different, suspended, or revoked/);
    assert.equal(db.statements.at(-1)?.statement, "ROLLBACK");
  }
});

test("does not accept a mismatched staff number on retry", async () => {
  const db = new FakeDatabase({
    account: { id: "existing-user-id", display_name: baseInput.displayName, account_active: true },
    membership: { id: "existing-membership-id", role: "teacher", status: "active" },
    staffNumber: "OTHER-STAFF",
  });
  await assert.rejects(() => provisionSchoolMember(db, baseInput), /staff profile does not match/);
});
