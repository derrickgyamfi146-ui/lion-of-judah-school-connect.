import test from "node:test";
import assert from "node:assert/strict";
import { createPendingGuardianLink, decideGuardianLink, parseGuardianLinkInput } from "./guardian-links.js";

const schoolId = "10000000-0000-4000-8000-000000000001";
const guardianId = "10000000-0000-4000-8000-000000000002";
const studentId = "20000000-0000-4000-8000-000000000001";
const adminId = "10000000-0000-4000-8000-000000000003";
const linkId = "20000000-0000-4000-8000-000000000002";

test("guardian link input requires valid guardian and student IDs", () => {
  assert.deepEqual(parseGuardianLinkInput({ guardianUserId: guardianId, studentId }), { guardianUserId: guardianId, studentId });
  assert.throws(() => parseGuardianLinkInput({ guardianUserId: "not-an-id", studentId }));
  assert.throws(() => parseGuardianLinkInput(null));
});

test("creating a guardian link always starts pending and writes an audit event", async () => {
  const calls: Array<{ sql: string; values?: unknown[] }> = [];
  const db = { query: async (sql: string, values?: unknown[]) => {
    calls.push(values === undefined ? { sql } : { sql, values });
    return { rows: sql.includes("INSERT INTO public.guardian_student_links")
      ? [{ linkId, guardianUserId: guardianId, studentId, status: "pending" }] : [] };
  }};
  const result = await createPendingGuardianLink(db, schoolId, adminId, { guardianUserId: guardianId, studentId });
  assert.equal(result.status, "pending");
  assert.equal(calls.length, 2);
  assert.match(calls[0]!.sql, /'pending'/);
  assert.match(calls[1]!.sql, /guardian_link_created/);
});

test("verification records the school administrator and audit event only for a pending link", async () => {
  const calls: Array<{ sql: string; values?: unknown[] }> = [];
  const db = { query: async (sql: string, values?: unknown[]) => {
    calls.push(values === undefined ? { sql } : { sql, values });
    return { rows: sql.startsWith("UPDATE public.guardian_student_links")
      ? [{ linkId, guardianUserId: guardianId, studentId, status: "verified" }] : [] };
  }};
  const result = await decideGuardianLink(db, schoolId, adminId, linkId, "verified");
  assert.equal(result?.status, "verified");
  assert.match(calls[0]!.sql, /verification_status = 'pending'/);
  assert.match(calls[0]!.sql, /verified_by = CASE WHEN/);
  assert.equal(calls[1]!.values?.[2], "guardian_link_verified");
  assert.deepEqual(calls[0]!.values, [schoolId, linkId, "verified", adminId]);
});

test("a previously decided guardian link cannot be decided again", async () => {
  const calls: string[] = [];
  const db = { query: async (sql: string) => {
    calls.push(sql);
    return { rows: [] };
  }};
  assert.equal(await decideGuardianLink(db, schoolId, adminId, linkId, "rejected"), null);
  assert.equal(calls.length, 1);
  assert.match(calls[0]!, /verification_status = 'pending'/);
});

test("missing guardian link is not treated as verified", async () => {
  const db = { query: async () => ({ rows: [] }) };
  assert.equal(await decideGuardianLink(db, schoolId, adminId, linkId, "verified"), null);
});


test("rejection records an audit event and leaves verification metadata unset", async () => {
  const calls: Array<{ sql: string; values?: unknown[] }> = [];
  const db = { query: async (sql: string, values?: unknown[]) => {
    calls.push(values === undefined ? { sql } : { sql, values });
    return { rows: sql.startsWith("UPDATE public.guardian_student_links")
      ? [{ linkId, guardianUserId: guardianId, studentId, status: "rejected" }] : [] };
  }};
  const result = await decideGuardianLink(db, schoolId, adminId, linkId, "rejected");
  assert.equal(result?.status, "rejected");
  assert.match(calls[0]!.sql, /verified_by = CASE WHEN/);
  assert.deepEqual(calls[0]!.values, [schoolId, linkId, "rejected", adminId]);
  assert.equal(calls[1]!.values?.[2], "guardian_link_rejected");
});
// The verification workflow intentionally uses synthetic UUIDs only.
