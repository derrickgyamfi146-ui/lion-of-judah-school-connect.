import type { Queryable } from "./database.js";

export type GuardianLinkDecision = "verified" | "rejected";

export interface GuardianLinkInput {
  guardianUserId: string;
  studentId: string;
}

export function parseGuardianLinkInput(value: unknown): GuardianLinkInput {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new Error("Provide a guardianUserId and studentId.");
  }
  const input = value as Record<string, unknown>;
  const guardianUserId = typeof input.guardianUserId === "string" ? input.guardianUserId : "";
  const studentId = typeof input.studentId === "string" ? input.studentId : "";
  const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
  if (!uuid.test(guardianUserId) || !uuid.test(studentId)) {
    throw new Error("guardianUserId and studentId must be valid IDs.");
  }
  return { guardianUserId, studentId };
}

export async function createPendingGuardianLink(
  db: Queryable,
  schoolId: string,
  actorUserId: string,
  input: GuardianLinkInput,
): Promise<Record<string, unknown>> {
  const result = await db.query(
    `INSERT INTO public.guardian_student_links
       (school_id, guardian_user_id, student_id, verification_status)
     VALUES ($1, $2, $3, 'pending')
     RETURNING id::text AS "linkId", guardian_user_id::text AS "guardianUserId",
               student_id::text AS "studentId", verification_status AS status`,
    [schoolId, input.guardianUserId, input.studentId],
  );
  const link = result.rows[0];
  if (!link) throw new Error("Guardian link could not be created.");
  await db.query(
    `INSERT INTO public.audit_events (school_id, actor_user_id, action, entity_type, entity_id, details)
     VALUES ($1, $2, 'guardian_link_created', 'guardian_student_link', $3, $4::jsonb)`,
    [schoolId, actorUserId, link.linkId, JSON.stringify({ guardianUserId: input.guardianUserId, studentId: input.studentId, status: "pending" })],
  );
  return link;
}

export async function decideGuardianLink(
  db: Queryable,
  schoolId: string,
  actorUserId: string,
  linkId: string,
  decision: GuardianLinkDecision,
): Promise<Record<string, unknown> | null> {
  const result = await db.query(
    `UPDATE public.guardian_student_links
        SET verification_status = $3,
            verified_by = CASE WHEN $3 = 'verified' THEN $4::uuid ELSE NULL END,
            verifier_role = CASE WHEN $3 = 'verified' THEN 'school_admin' ELSE NULL END,
            verified_at = CASE WHEN $3 = 'verified' THEN now() ELSE NULL END
      WHERE school_id = $1 AND id = $2 AND verification_status = 'pending'
      RETURNING id::text AS "linkId", guardian_user_id::text AS "guardianUserId",
                student_id::text AS "studentId", verification_status AS status`,
    [schoolId, linkId, decision, actorUserId],
  );
  const link = result.rows[0];
  if (!link) return null;
  await db.query(
    `INSERT INTO public.audit_events (school_id, actor_user_id, action, entity_type, entity_id, details)
     VALUES ($1, $2, $3, 'guardian_student_link', $4, $5::jsonb)`,
    [schoolId, actorUserId, decision === "verified" ? "guardian_link_verified" : "guardian_link_rejected", linkId, JSON.stringify({ guardianUserId: link.guardianUserId, studentId: link.studentId, status: decision })],
  );
  return link;
}

export async function listPendingGuardianLinks(
  db: Queryable,
  schoolId: string,
): Promise<{ items: Record<string, unknown>[] }> {
  const result = await db.query(
    `SELECT id::text AS "linkId",
            guardian_user_id::text AS "guardianUserId",
            student_id::text AS "studentId",
            verification_status AS status,
            created_at AS "createdAt"
       FROM public.guardian_student_links
      WHERE school_id = $1 AND verification_status = 'pending'
      ORDER BY created_at, id`,
    [schoolId],
  );
  return { items: result.rows };
}
