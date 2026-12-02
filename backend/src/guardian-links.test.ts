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
    calls.push({ sql, values });
    return { rows: sql.includes("INSERT INTO public.guardian_student_links")
      ? [{ linkId, guardianUserId: guardianId, studentId, status: "pending" }] : [] };
  }};
  const result = await createPendingGuardianLink(db, schoolId, adminId, { guardianUserId: guardianId, studentId });
  assert.equal(result.status, "pending");
  assert.equal(calls.length, 2);
  assert.match(calls[0]!.sql, /'pending'/);
  assert.match(calls[1]!.sql, /guardian_link_created/);
});

test("verification records the school administrator and audit event", async () => {
  const calls: Array<{ sql: string; values?: unknown[] }> = [];
  const db = { query: async (sql: string, values?: unknown[]) => {
    calls.push({ sql, values });
    return { rows: sql.startsWith("UPDATE public.guardian_student_links")
      ? [{ linkId, guardianUserId: guardianId, studentId, status: "verified" }] : [] };
  }};
  const result = await decideGuardianLink(db, schoolId, adminId, linkId, "verified");
  assert.equal(result?.status, "verified");
  assert.match(calls[0]!.sql, /verified_by = CASE WHEN/);
  assert.match(calls[1]!.sql, /guardian_link_verified/);
  assert.deepEqual(calls[0]!.values, [schoolId, linkId, "verified", adminId]);
});

test("missing guardian link is not treated as verified", async () => {
  const db = { query: async () => ({ rows: [] }) };
  assert.equal(await decideGuardianLink(db, schoolId, adminId, linkId, "verified"), null);
});

// The verification workflow intentionally uses synthetic UUIDs only.
