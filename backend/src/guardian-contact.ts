import type { Queryable } from "./database.js";

export interface GuardianContactInput {
  subject: string;
  message: string;
  studentId: string | null;
}

export function parseGuardianContactInput(value: unknown): GuardianContactInput {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new Error("Provide a subject and message.");
  }
  const input = value as Record<string, unknown>;
  const subject = typeof input.subject === "string" ? input.subject.trim() : "";
  const message = typeof input.message === "string" ? input.message.trim() : "";
  const studentId = input.studentId === undefined || input.studentId === null ? null : input.studentId;
  if (subject.length < 1 || subject.length > 120 || message.length < 1 || message.length > 4000 ||
      (studentId !== null && (typeof studentId !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(studentId)))) {
    throw new Error("Subject must be 1–120 characters, message 1–4000 characters, and child must be a valid linked child.");
  }
  return { subject, message, studentId: studentId as string | null };
}

export async function createGuardianContactRequest(
  db: Queryable, schoolId: string, guardianUserId: string, input: GuardianContactInput,
): Promise<Record<string, unknown>> {
  const result = await db.query(
    `INSERT INTO public.guardian_contact_requests
       (school_id, guardian_user_id, student_id, subject, message)
     SELECT $1, $2, $3, $4, $5
      WHERE $3::uuid IS NULL
         OR EXISTS (
           SELECT 1 FROM public.guardian_student_links gsl
            JOIN public.students st ON st.school_id = gsl.school_id AND st.id = gsl.student_id
           WHERE gsl.school_id = $1 AND gsl.guardian_user_id = $2
             AND gsl.student_id = $3 AND gsl.verification_status = 'verified'
             AND st.student_status = 'active'
         )
     RETURNING id::text AS "requestId", status, created_at AS "createdAt"`,
    [schoolId, guardianUserId, input.studentId, input.subject, input.message],
  );
  if (!result.rows[0]) throw new Error("The selected child is not verified for this account.");
  return result.rows[0];
}

export async function listGuardianContactRequests(
  db: Queryable, schoolId: string, guardianUserId: string, isAdmin: boolean,
): Promise<{ items: Record<string, unknown>[] }> {
  const result = await db.query(
    `SELECT req.id::text AS "requestId", req.subject, req.message, req.status,
            req.student_id::text AS "studentId", req.staff_reply AS "staffReply",
            req.created_at AS "createdAt", req.replied_at AS "repliedAt"
            ${isAdmin ? ', req.guardian_user_id::text AS "guardianUserId", g.display_name AS "guardianName"' : ""}
       FROM public.guardian_contact_requests req
       ${isAdmin ? "LEFT JOIN LATERAL public.list_school_guardians($1) g ON g.user_id = req.guardian_user_id" : ""}
      WHERE req.school_id = $1
        AND (${isAdmin ? "true" : "req.guardian_user_id = $2"})
      ORDER BY CASE WHEN req.status = 'open' THEN 0 ELSE 1 END, req.created_at DESC, req.id DESC
      LIMIT 100`,
    isAdmin ? [schoolId] : [schoolId, guardianUserId],
  );
  return { items: result.rows };
}

export async function replyToGuardianContactRequest(
  db: Queryable, schoolId: string, requestId: string, adminUserId: string,
  staffReply: string, status: "responded" | "closed",
): Promise<Record<string, unknown> | null> {
  const result = await db.query(
    `WITH updated AS (
       UPDATE public.guardian_contact_requests
          SET staff_reply = $4, replied_by = $3, replied_at = now(), status = $5
        WHERE school_id = $1 AND id = $2 AND status = 'open'
        RETURNING id, guardian_user_id, status
     ), audited AS (
       INSERT INTO public.audit_events (school_id, actor_user_id, action, entity_type, entity_id, details)
       SELECT $1, $3, 'guardian_contact_request_replied', 'guardian_contact_request', id,
              jsonb_build_object('guardianUserId', guardian_user_id, 'status', status)
         FROM updated
     )
     SELECT id::text AS "requestId", status FROM updated`,
    [schoolId, requestId, adminUserId, staffReply, status],
  );
  return result.rows[0] ?? null;
}
