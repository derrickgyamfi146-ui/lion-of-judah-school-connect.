import test from "node:test";
import assert from "node:assert/strict";
import { createGuardianLinkRequest, decideGuardianLinkRequest, listGuardianLinkRequests, parseGuardianLinkRequestInput } from "./guardian-link-requests.js";

const schoolId = "10000000-0000-4000-8000-000000000001";
const guardianId = "10000000-0000-4000-8000-000000000002";
const adminId = "10000000-0000-4000-8000-000000000003";
const requestId = "20000000-0000-4000-8000-000000000001";

test("parent request accepts bounded admission number and normalized learner name", () => {
  assert.deepEqual(parseGuardianLinkRequestInput({
    admissionNumber: " LOJ-001 ", learnerName: "  Ama   Mensah ",
  }), { admissionNumber: "LOJ-001", learnerName: "Ama Mensah" });
  assert.throws(() => parseGuardianLinkRequestInput({ admissionNumber: "", learnerName: "Ama" }));
  assert.throws(() => parseGuardianLinkRequestInput(null));
});

test("guardian request is stored against authenticated guardian and never returns student data", async () => {
  let sql = "";
  let values: unknown[] = [];
  const db = { query: async (statement: string, params?: unknown[]) => {
    sql = statement; values = params ?? []; return { rows: [] };
  }};
  await createGuardianLinkRequest(db, schoolId, guardianId, {
    admissionNumber: "LOJ-001", learnerName: "Ama Mensah",
  });
  assert.match(sql, /INSERT INTO public\.guardian_link_requests/);
  assert.match(sql, /ON CONFLICT/);
  assert.match(sql, /DO NOTHING/);
  assert.doesNotMatch(sql, /DO UPDATE/);
  assert.deepEqual(values, [schoolId, guardianId, "LOJ-001", "Ama Mensah"]);
});

test("duplicate pending guardian requests are no-op inserts, not guardian updates", async () => {
  const statements: string[] = [];
  const db = { query: async (statement: string) => {
    statements.push(statement);
    return { rows: [] };
  }};
  const input = { admissionNumber: "LOJ-001", learnerName: "Ama Mensah" };
  await createGuardianLinkRequest(db, schoolId, guardianId, input);
  await createGuardianLinkRequest(db, schoolId, guardianId, input);
  assert.equal(statements.length, 2);
  for (const sql of statements) {
    assert.match(sql, /ON CONFLICT \(school_id, guardian_user_id, admission_number\)/);
    assert.match(sql, /WHERE status = 'pending'\s+DO NOTHING/);
    assert.doesNotMatch(sql, /DO UPDATE/);
  }
});

test("guardian can list only their own request status", async () => {
  let sql = "";
  const db = { query: async (statement: string) => {
    sql = statement; return { rows: [{ requestId, status: "pending" }] };
  }};
  const result = await listGuardianLinkRequests(db, schoolId, guardianId, false);
  assert.match(sql, /guardian_user_id = \$2/);
  assert.match(sql, /req\.expires_at <= now\(\).*THEN 'expired'/s);
  assert.equal(result.items[0]?.status, "pending");
});

test("school admin queue is school-scoped and includes only pending requests", async () => {
  let sql = "";
  const db = { query: async (statement: string) => {
    sql = statement; return { rows: [] };
  }};
  await listGuardianLinkRequests(db, schoolId, adminId, true);
  assert.match(sql, /req\.status = 'pending' AND req\.expires_at > now\(\)/);
  assert.doesNotMatch(sql, /guardian_user_id = \$2/);
  assert.match(sql, /public\.list_school_guardians/);
  assert.match(sql, /guardianName/);
});

test("approval matches active learner by both admission number and exact normalized name", async () => {
  let sql = "";
  const db = { query: async (statement: string) => {
    sql = statement; return { rows: [{ requestId, studentId: "20000000-0000-4000-8000-000000000002", status: "verified" }] };
  }};
  const result = await decideGuardianLinkRequest(db, schoolId, adminId, requestId, "verified");
  assert.equal(result?.status, "verified");
  assert.match(sql, /st\.admission_number = req\.admission_number/);
  assert.match(sql, /lower\(trim\(st\.display_name\)\) = lower\(trim\(req\.learner_name\)\)/);
  assert.match(sql, /INSERT INTO public\.guardian_student_links/);
  assert.match(sql, /INSERT INTO public\.audit_events/);
});

test("expired or mismatched request cannot be approved", async () => {
  const db = { query: async () => ({ rows: [] }) };
  assert.equal(await decideGuardianLinkRequest(db, schoolId, adminId, requestId, "verified"), null);
});

test("rejection records audit and does not create a guardian student link", async () => {
  let sql = "";
  const db = { query: async (statement: string) => {
    sql = statement; return { rows: [{ requestId, status: "rejected" }] };
  }};
  const result = await decideGuardianLinkRequest(db, schoolId, adminId, requestId, "rejected");
  assert.equal(result?.status, "rejected");
  assert.match(sql, /guardian_link_request_rejected/);
  assert.doesNotMatch(sql, /INSERT INTO public\.guardian_student_links/);
});
