import assert from "node:assert/strict";
import test from "node:test";
import { hashAdminActivationCode } from "./admin-activation-code.js";
import {
  bootstrapInitialSchoolAdmin,
  validateInitialSchoolAdminInput,
  type BootstrapDatabase,
} from "./initial-admin-bootstrap.js";

const testPepper = "unit-test-only-admin-activation-pepper-32bytes";

const input = {
  schoolName: "Lion of Judah International School",
  adminDisplayName: "Approved School Administrator",
  supabaseUserId: "20000000-0000-4000-8000-000000000003",
  operatorReference: "Synthetic school-approved operator",
  activationCode: "01234567",
  activationCodePepper: testPepper,
};

class FakeDatabase implements BootstrapDatabase {
  readonly statements: Array<{ statement: string; values: unknown[] }> = [];

  constructor(
    private readonly options: {
      isRuntimeRole?: boolean;
      ownsTables?: boolean;
      schoolCount?: number;
      accountCount?: number;
      membershipCount?: number;
    } = {},
  ) {}

  async query(
    statement: string,
    values: unknown[] = [],
  ): Promise<{ rows: Record<string, unknown>[] }> {
    this.statements.push({ statement, values });

    if (statement.includes("SELECT current_user AS role_name")) {
      return {
        rows: [{
          role_name: "school_schema_owner",
          is_runtime_api_role: this.options.isRuntimeRole ?? false,
          owns_bootstrap_tables: this.options.ownsTables ?? true,
        }],
      };
    }
    if (statement.includes("AS school_count")) {
      return {
        rows: [{
          school_count: this.options.schoolCount ?? 0,
          account_count: this.options.accountCount ?? 0,
          membership_count: this.options.membershipCount ?? 0,
        }],
      };
    }
    if (statement.includes("INSERT INTO public.schools")) {
      return { rows: [{ id: "school-id-1" }] };
    }
    if (statement.includes("INSERT INTO public.user_accounts")) {
      return { rows: [{ id: "admin-user-id-1" }] };
    }
    if (statement.includes("INSERT INTO public.school_memberships")) {
      return { rows: [{ id: "membership-id-1" }] };
    }
    return { rows: [] };
  }
}

test("validates and normalizes the initial admin input", () => {
  assert.deepEqual(validateInitialSchoolAdminInput({
    schoolName: "  Lion of Judah International School  ",
    adminDisplayName: "  Approved Admin  ",
    supabaseUserId: "  20000000-0000-4000-8000-000000000003  ",
    operatorReference: "  Synthetic school-approved operator  ",
    activationCode: "  01234567  ",
    activationCodePepper: testPepper,
  }), {
    schoolName: "Lion of Judah International School",
    adminDisplayName: "Approved Admin",
    supabaseUserId: "20000000-0000-4000-8000-000000000003",
    operatorReference: "Synthetic school-approved operator",
    activationCode: "01234567",
    activationCodePepper: testPepper,
    locale: "en-GH",
  });
});

test("rejects blank, overlong and control-character provisioning values", () => {
  assert.throws(() => validateInitialSchoolAdminInput({
    ...input, schoolName: " ",
  }), /School name/);
  assert.throws(() => validateInitialSchoolAdminInput({
    ...input, adminDisplayName: "x".repeat(161),
  }), /Administrator display name/);
  assert.throws(() => validateInitialSchoolAdminInput({
    ...input, supabaseUserId: "uid\nforged",
  }), /Supabase user ID/);
  assert.throws(() => validateInitialSchoolAdminInput({
    ...input, activationCode: "guessable-code",
  }), /activation code/);
});

test("creates the school, administrator, membership and audit event in one transaction", async () => {
  const db = new FakeDatabase();
  const result = await bootstrapInitialSchoolAdmin(db, input);

  assert.deepEqual(result, {
    schoolId: "school-id-1",
    adminUserId: "admin-user-id-1",
    membershipId: "membership-id-1",
  });
  assert.equal(db.statements[0]?.statement, "BEGIN");
  assert.equal(db.statements.at(-1)?.statement, "COMMIT");

  const sql = db.statements.map((entry) => entry.statement).join("\n");
  assert.match(sql, /pg_advisory_xact_lock/);
  assert.match(sql, /INSERT INTO public\.schools/);
  assert.match(sql, /INSERT INTO public\.user_accounts/);
  assert.match(sql, /'school_admin', 'pending'/);
  assert.match(sql, /INSERT INTO public\.admin_activation_codes/);
  const activationInsert = db.statements.find((entry) =>
    entry.statement.includes("INSERT INTO public.admin_activation_codes"),
  );
  assert.ok(activationInsert);
  assert.equal(
    activationInsert.values[3],
    hashAdminActivationCode(input.activationCode, input.activationCodePepper),
  );
  assert.notEqual(activationInsert.values[3], input.activationCode);
  assert.match(sql, /initial_school_admin_created_pending_activation/);
  assert.match(sql, /actor_user_id, action/);
  assert.equal(
    db.statements.find((entry) => entry.statement.includes("INSERT INTO public.user_accounts"))?.values[0],
    input.supabaseUserId,
  );
});

test("rejects the runtime API role and rolls the transaction back", async () => {
  const db = new FakeDatabase({ isRuntimeRole: true });
  await assert.rejects(
    () => bootstrapInitialSchoolAdmin(db, input),
    /runtime database role/,
  );
  assert.equal(db.statements.at(-1)?.statement, "ROLLBACK");
  assert.equal(
    db.statements.some((entry) => entry.statement.includes("INSERT INTO public.schools")),
    false,
  );
});

test("rejects a connection that does not own all bootstrap tables", async () => {
  const db = new FakeDatabase({ ownsTables: false });
  await assert.rejects(
    () => bootstrapInitialSchoolAdmin(db, input),
    /trusted owner/,
  );
  assert.equal(db.statements.at(-1)?.statement, "ROLLBACK");
});

test("refuses to create a second school or administrator in a populated database", async () => {
  const db = new FakeDatabase({ schoolCount: 1, accountCount: 1, membershipCount: 1 });
  await assert.rejects(
    () => bootstrapInitialSchoolAdmin(db, input),
    /only on an empty school database/,
  );
  assert.equal(db.statements.at(-1)?.statement, "ROLLBACK");
  assert.equal(
    db.statements.some((entry) => entry.statement.includes("INSERT INTO public.schools")),
    false,
  );
});

test("also refuses orphan accounts or memberships in an otherwise empty database", async () => {
  const db = new FakeDatabase({ accountCount: 1 });
  await assert.rejects(
    () => bootstrapInitialSchoolAdmin(db, input),
    /only on an empty school database/,
  );
});
