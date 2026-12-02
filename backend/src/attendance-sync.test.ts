import assert from "node:assert/strict";
import { test } from "node:test";
import type { Queryable } from "./database.js";
import {
  AttendanceInputError,
  parseAttendanceOperations,
  submitAttendanceOperations,
} from "./attendance-sync.js";

const operationInput = {
  operationId: "10000000-0000-4000-8000-000000000071",
  classId: "10000000-0000-4000-8000-000000000041",
  studentId: "10000000-0000-4000-8000-000000000051",
  attendanceDate: "2026-12-01",
  status: "present",
  deviceRecordedAt: "2026-12-01T08:00:00.000Z",
};

function fakeDatabase(options?: { rejectAttendance?: boolean; noEnrollment?: boolean }): Queryable {
  const receipts = new Map<string, Record<string, unknown>>();
  let nextId = 0;
  return {
    async query(sql, values = []) {
      if (sql.includes("FROM public.student_class_enrollments")) {
        return { rows: options?.noEnrollment ? [] : [{ enrollment: true }] };
      }
      if (sql.includes("FROM public.sync_operation_receipts")) {
        const row = receipts.get(String(values[0]));
        return { rows: row ? [row] : [] };
      }
      if (sql.includes("INSERT INTO public.attendance_records")) {
        if (options?.rejectAttendance) {
          throw Object.assign(new Error("permission denied"), { code: "42501" });
        }
        nextId += 1;
        return { rows: [{ id: `20000000-0000-4000-8000-0000000000${nextId}` }] };
      }
      if (sql.includes("INSERT INTO public.sync_operation_receipts")) {
        const outcome = JSON.parse(String(values[4])) as Record<string, unknown>;
        receipts.set(String(values[0]), {
          schoolId: String(values[1]),
          actorUserId: String(values[2]),
          payloadHash: String(values[3]),
          outcomeStatus: sql.includes("'accepted'") ? "accepted" : "rejected",
          outcome,
        });
        return { rows: [] };
      }
      return { rows: [] };
    },
  };
}

test("attendance parser rejects client-supplied actor identity", () => {
  assert.throws(
    () => parseAttendanceOperations({ operations: [{ ...operationInput, actorUserId: "spoofed" }] }),
    AttendanceInputError,
  );
});

test("attendance parser rejects invalid dates and unknown statuses", () => {
  assert.throws(
    () => parseAttendanceOperations({ operations: [{ ...operationInput, attendanceDate: "2026-02-30" }] }),
    AttendanceInputError,
  );
  assert.throws(
    () => parseAttendanceOperations({ operations: [{ ...operationInput, status: "unknown" }] }),
    AttendanceInputError,
  );
});

test("attendance parser normalizes optional reasons", () => {
  const parsed = parseAttendanceOperations({ operations: [operationInput] });
  assert.equal(parsed[0]?.reason, null);
  assert.equal(parsed[0]?.status, "present");
});

test("attendance submission stores a receipt and retry returns already_applied", async () => {
  const db = fakeDatabase();
  const [operation] = parseAttendanceOperations({ operations: [operationInput] });
  assert.ok(operation);
  const first = await submitAttendanceOperations(
    db, "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000011", "school_admin", [operation],
  );
  const second = await submitAttendanceOperations(
    db, "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000011", "school_admin", [operation],
  );
  assert.equal(first.results[0]?.status, "accepted");
  assert.equal(second.results[0]?.status, "already_applied");
});

test("unauthorized attendance is rejected and its result is remembered", async () => {
  const db = fakeDatabase({ rejectAttendance: true });
  const [operation] = parseAttendanceOperations({ operations: [operationInput] });
  assert.ok(operation);
  const result = await submitAttendanceOperations(
    db, "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000011", "teacher", [operation],
  );
  assert.equal(result.results[0]?.status, "rejected");
  assert.equal(result.results[0]?.errorCode, "NOT_AUTHORIZED_FOR_CLASS");
});

test("attendance outside the student's dated class enrollment is rejected", async () => {
  const db = fakeDatabase({ noEnrollment: true });
  const [operation] = parseAttendanceOperations({ operations: [operationInput] });
  assert.ok(operation);
  const result = await submitAttendanceOperations(
    db, "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000011", "school_admin", [operation],
  );
  assert.equal(result.results[0]?.status, "rejected");
  assert.equal(result.results[0]?.errorCode, "STUDENT_OR_CLASS_NOT_FOUND");
});

test("reusing an operation ID with a changed payload returns conflict", async () => {
  const db = fakeDatabase();
  const [original] = parseAttendanceOperations({ operations: [operationInput] });
  const [changed] = parseAttendanceOperations({
    operations: [{ ...operationInput, status: "late" }],
  });
  assert.ok(original && changed);
  await submitAttendanceOperations(
    db, "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000011", "school_admin", [original],
  );
  const result = await submitAttendanceOperations(
    db, "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000011", "school_admin", [changed],
  );
  assert.equal(result.results[0]?.status, "conflict");
});
