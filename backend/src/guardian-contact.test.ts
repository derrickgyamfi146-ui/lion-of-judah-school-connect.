import test from "node:test";
import assert from "node:assert/strict";
import { createGuardianContactRequest, listGuardianContactRequests, parseGuardianContactInput, replyToGuardianContactRequest } from "./guardian-contact.js";

const schoolId = "10000000-0000-4000-8000-000000000001";
const guardianId = "10000000-0000-4000-8000-000000000002";
const adminId = "10000000-0000-4000-8000-000000000003";
const requestId = "20000000-0000-4000-8000-000000000001";

test("guardian contact input is bounded and accepts optional child scope", () => {
  assert.deepEqual(parseGuardianContactInput({ subject: "Fees", message: "Please explain", studentId: null }), { subject: "Fees", message: "Please explain", studentId: null });
  assert.throws(() => parseGuardianContactInput({ subject: "", message: "Help" }));
  assert.throws(() => parseGuardianContactInput({ subject: "Help", message: "x".repeat(4001) }));
});

test("contact request is created only for a verified linked child when child is selected", async () => {
  let sql = ""; let values: unknown[] = [];
  const db = { query: async (statement: string, params?: unknown[]) => { sql = statement; values = params ?? []; return { rows: [{ requestId, status: "open" }] }; } };
  await createGuardianContactRequest(db, schoolId, guardianId, { subject: "Attendance", message: "Please call me.", studentId: null });
  assert.match(sql, /guardian_student_links/);
  assert.match(sql, /verification_status = 'verified'/);
  assert.deepEqual(values, [schoolId, guardianId, null, "Attendance", "Please call me."]);
});

test("guardian history is limited to own account", async () => {
  let sql = "";
  const db = { query: async (statement: string) => { sql = statement; return { rows: [] }; } };
  await listGuardianContactRequests(db, schoolId, guardianId, false);
  assert.match(sql, /guardian_user_id = \$2/);
});

test("admin inbox is school-scoped and resolves names through approved directory function", async () => {
  let sql = "";
  const db = { query: async (statement: string) => { sql = statement; return { rows: [] }; } };
  await listGuardianContactRequests(db, schoolId, adminId, true);
  assert.match(sql, /public\.list_school_guardians/);
  assert.match(sql, /req\.school_id = \$1/);
});

test("admin reply records status and audit event", async () => {
  let sql = ""; let values: unknown[] = [];
  const db = { query: async (statement: string, params?: unknown[]) => { sql = statement; values = params ?? []; return { rows: [{ requestId, status: "responded" }] }; } };
  const result = await replyToGuardianContactRequest(db, schoolId, requestId, adminId, "Please visit the office.", "responded");
  assert.equal(result?.status, "responded");
  assert.match(sql, /guardian_contact_request_replied/);
  assert.match(sql, /status = 'open'/);
  assert.deepEqual(values, [schoolId, requestId, adminId, "Please visit the office.", "responded"]);
});
