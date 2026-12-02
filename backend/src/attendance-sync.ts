import { createHash } from "node:crypto";
import type { Queryable } from "./database.js";

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const STATUSES = new Set(["present", "absent", "late", "excused"]);
const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

export interface AttendanceOperation {
  operationId: string;
  classId: string;
  studentId: string;
  attendanceDate: string;
  status: "present" | "absent" | "late" | "excused";
  reason: string | null;
  deviceRecordedAt: string;
}

export interface AttendanceOperationResult {
  operationId: string;
  status: "accepted" | "already_applied" | "rejected" | "conflict";
  serverRecordId?: string;
  errorCode?: string;
}

export class AttendanceInputError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "AttendanceInputError";
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function validDate(value: string): boolean {
  if (!DATE_PATTERN.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00.000Z`);
  return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

export function parseAttendanceOperations(value: unknown): AttendanceOperation[] {
  if (!isRecord(value) || !Array.isArray(value.operations)) {
    throw new AttendanceInputError("The request must contain an operations array.");
  }
  if (value.operations.length < 1 || value.operations.length > 200) {
    throw new AttendanceInputError("Submit between 1 and 200 attendance operations.");
  }

  return value.operations.map((entry, index) => {
    if (!isRecord(entry)) {
      throw new AttendanceInputError(`Operation ${index + 1} must be an object.`);
    }
    if ("actorUserId" in entry || "recordedBy" in entry || "userId" in entry) {
      throw new AttendanceInputError("Actor identity must come from the authenticated session.");
    }
    const operationId = entry.operationId;
    const classId = entry.classId;
    const studentId = entry.studentId;
    const attendanceDate = entry.attendanceDate;
    const status = entry.status;
    const deviceRecordedAt = entry.deviceRecordedAt;
    const reason = entry.reason;

    if (typeof operationId !== "string" || !UUID_PATTERN.test(operationId)
      || typeof classId !== "string" || !UUID_PATTERN.test(classId)
      || typeof studentId !== "string" || !UUID_PATTERN.test(studentId)) {
      throw new AttendanceInputError(`Operation ${index + 1} contains an invalid identifier.`);
    }
    if (typeof attendanceDate !== "string" || !validDate(attendanceDate)) {
      throw new AttendanceInputError(`Operation ${index + 1} contains an invalid attendance date.`);
    }
    if (typeof status !== "string" || !STATUSES.has(status)) {
      throw new AttendanceInputError(`Operation ${index + 1} contains an invalid attendance status.`);
    }
    if (typeof deviceRecordedAt !== "string" || !Number.isFinite(Date.parse(deviceRecordedAt))) {
      throw new AttendanceInputError(`Operation ${index + 1} contains an invalid device timestamp.`);
    }
    if (reason !== undefined && reason !== null && (typeof reason !== "string" || reason.length > 500)) {
      throw new AttendanceInputError(`Operation ${index + 1} has an invalid reason.`);
    }

    return {
      operationId,
      classId,
      studentId,
      attendanceDate,
      status: status as AttendanceOperation["status"],
      reason: typeof reason === "string" ? reason : null,
      deviceRecordedAt,
    };
  });
}

function databaseCode(error: unknown): string | undefined {
  if (!isRecord(error) || typeof error.code !== "string") return undefined;
  return error.code;
}

function rejectionCode(error: unknown): string | undefined {
  switch (databaseCode(error)) {
    case "42501": return "NOT_AUTHORIZED_FOR_CLASS";
    case "23503": return "STUDENT_OR_CLASS_NOT_FOUND";
    case "23505": return "ATTENDANCE_ALREADY_EXISTS";
    case "23514": return "INVALID_ATTENDANCE";
    default: return undefined;
  }
}

function receiptOutcome(value: unknown): Record<string, unknown> {
  return isRecord(value) ? value : {};
}

export async function submitAttendanceOperations(
  db: Queryable,
  schoolId: string,
  actorUserId: string,
  actorRole: string,
  operations: AttendanceOperation[],
): Promise<{ results: AttendanceOperationResult[] }> {
  if (actorRole !== "school_admin" && actorRole !== "teacher") {
    throw new AttendanceInputError("Only school administrators and assigned teachers can submit attendance.");
  }

  const results: AttendanceOperationResult[] = [];
  for (const operation of operations) {
    const payloadHash = createHash("sha256")
      .update(JSON.stringify(operation))
      .digest("hex");

    await db.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [operation.operationId]);
    const previous = await db.query(
      `SELECT school_id::text AS "schoolId", actor_user_id::text AS "actorUserId",
              payload_sha256 AS "payloadHash", outcome_status AS "outcomeStatus",
              outcome_json AS "outcome"
         FROM public.sync_operation_receipts
        WHERE operation_id = $1`,
      [operation.operationId],
    );

    if (previous.rows[0]) {
      const receipt = previous.rows[0];
      if (receipt.schoolId !== schoolId || receipt.actorUserId !== actorUserId
        || receipt.payloadHash !== payloadHash) {
        results.push({ operationId: operation.operationId, status: "conflict" });
      } else {
        const outcome = receiptOutcome(receipt.outcome);
        if (receipt.outcomeStatus === "accepted") {
          results.push({
            operationId: operation.operationId,
            status: "already_applied",
            ...(typeof outcome.serverRecordId === "string" ? { serverRecordId: outcome.serverRecordId } : {}),
          });
        } else {
          results.push({
            operationId: operation.operationId,
            status: "rejected",
            ...(typeof outcome.errorCode === "string" ? { errorCode: outcome.errorCode } : {}),
          });
        }
      }
      continue;
    }

    await db.query("SAVEPOINT attendance_operation");
    let recordId: string | undefined;
    let failureCode: string | undefined;
    try {
      const enrollment = await db.query(
        `SELECT 1
           FROM public.student_class_enrollments
          WHERE school_id = $1 AND student_id = $2 AND class_id = $3
            AND start_date <= $4::date
            AND (end_date IS NULL OR end_date >= $4::date)
          LIMIT 1`,
        [schoolId, operation.studentId, operation.classId, operation.attendanceDate],
      );
      if (enrollment.rows.length === 0) {
        throw Object.assign(new Error("No matching class enrollment exists for the attendance date."), {
          code: "23503",
        });
      }
      const inserted = await db.query(
        `INSERT INTO public.attendance_records(
           school_id, student_id, class_id, attendance_date, status, reason,
           recorded_by, recorded_by_role, operation_id, device_recorded_at
         ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
         RETURNING id::text AS id`,
        [
          schoolId, operation.studentId, operation.classId, operation.attendanceDate,
          operation.status, operation.reason, actorUserId, actorRole,
          operation.operationId, operation.deviceRecordedAt,
        ],
      );
      const id = inserted.rows[0]?.id;
      if (typeof id !== "string") throw new Error("Attendance insert returned no record ID.");
      recordId = id;
      await db.query(
        `INSERT INTO public.sync_operation_receipts(
           operation_id, school_id, actor_user_id, operation_type,
           payload_sha256, outcome_status, outcome_json
         ) VALUES ($1,$2,$3,'attendance.create',$4,'accepted',$5::jsonb)`,
        [operation.operationId, schoolId, actorUserId, payloadHash, JSON.stringify({ serverRecordId: id })],
      );
      await db.query("RELEASE SAVEPOINT attendance_operation");
      results.push({ operationId: operation.operationId, status: "accepted", serverRecordId: id });
      continue;
    } catch (error) {
      failureCode = rejectionCode(error);
      if (!failureCode) throw error;
      await db.query("ROLLBACK TO SAVEPOINT attendance_operation");
      await db.query("RELEASE SAVEPOINT attendance_operation");
    }

    await db.query("SAVEPOINT attendance_rejection");
    try {
      await db.query(
        `INSERT INTO public.sync_operation_receipts(
           operation_id, school_id, actor_user_id, operation_type,
           payload_sha256, outcome_status, outcome_json
         ) VALUES ($1,$2,$3,'attendance.create',$4,'rejected',$5::jsonb)`,
        [operation.operationId, schoolId, actorUserId, payloadHash, JSON.stringify({ errorCode: failureCode })],
      );
      await db.query("RELEASE SAVEPOINT attendance_rejection");
      results.push({ operationId: operation.operationId, status: "rejected", errorCode: failureCode });
    } catch (error) {
      await db.query("ROLLBACK TO SAVEPOINT attendance_rejection");
      await db.query("RELEASE SAVEPOINT attendance_rejection");
      if (databaseCode(error) === "23505") {
        results.push({ operationId: operation.operationId, status: "conflict" });
      } else if (databaseCode(error) === "42501") {
        results.push({ operationId: operation.operationId, status: "rejected", errorCode: failureCode });
      } else {
        throw error;
      }
    }
  }
  return { results };
}
