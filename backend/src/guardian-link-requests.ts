import type { Queryable } from "./database.js";

export interface GuardianLinkRequestInput {
  admissionNumber: string;
  learnerName: string;
}

export function parseGuardianLinkRequestInput(value: unknown): GuardianLinkRequestInput {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new Error("Provide the child's admission number and full name.");
  }
  const input = value as Record<string, unknown>;
  const admissionNumber = typeof input.admissionNumber === "string" ? input.admissionNumber.trim() : "";
  const learnerName = typeof input.learnerName === "string" ? input.learnerName.trim().replace(/\s+/g, " ") : "";
  if (admissionNumber.length < 1 || admissionNumber.length > 64 ||
      learnerName.length < 1 || learnerName.length > 160) {
    throw new Error("Admission number must be 1–64 characters and child's name 1–160 characters.");
  }
  return { admissionNumber, learnerName };
}

export async function createGuardianLinkRequest(
  db: Queryable, schoolId: string, guardianUserId: string,
  input: GuardianLinkRequestInput,
): Promise<void> {
  // Guardians may insert their own requests but cannot update pending rows under RLS.
  // Treat an exact pending duplicate as a successful no-op instead of attempting an UPDATE.
  await db.query(
    `INSERT INTO public.guardian_link_requests
       (school_id, guardian_user_id, admission_number, learner_name)
     VALUES ($1, $2, $3, $4)
     ON CONFLICT (school_id, guardian_user_id, admission_number)
       WHERE status = 'pending'
     DO NOTHING`,
    [schoolId, guardianUserId, input.admissionNumber, input.learnerName],
  );
}

export async function listGuardianLinkRequests(
  db: Queryable, schoolId: string, guardianUserId: string, isAdmin: boolean,
): Promise<{ items: Record<string, unknown>[] }> {
  const result = await db.query(
    `SELECT req.id::text AS "requestId",
            req.admission_number AS "admissionNumber",
            req.learner_name AS "learnerName",
            CASE WHEN req.status = 'pending' AND req.expires_at <= now()
                 THEN 'expired' ELSE req.status END AS status,
            req.created_at AS "createdAt",
            req.expires_at AS "expiresAt"
            ${isAdmin ? ', g.user_id::text AS "guardianUserId", g.display_name AS "guardianName"' : ""}
       FROM public.guardian_link_requests req
       ${isAdmin ? "LEFT JOIN LATERAL public.list_school_guardians($1) g ON g.user_id = req.guardian_user_id" : ""}
      WHERE req.school_id = $1
        AND (${isAdmin ? "req.status = 'pending' AND req.expires_at > now()" : "req.guardian_user_id = $2"})
      ORDER BY req.created_at DESC, req.id DESC
      LIMIT 100`,
    isAdmin ? [schoolId] : [schoolId, guardianUserId],
  );
  return { items: result.rows };
}

export async function decideGuardianLinkRequest(
  db: Queryable, schoolId: string, actorUserId: string,
  requestId: string, decision: "verified" | "rejected",
): Promise<Record<string, unknown> | null> {
  if (decision === "rejected") {
    const result = await db.query(
      `WITH decided AS (
         UPDATE public.guardian_link_requests
            SET status = 'rejected'
          WHERE school_id = $1 AND id = $2 AND status = 'pending'
            AND expires_at > now()
          RETURNING id, guardian_user_id, admission_number
       ), audited AS (
         INSERT INTO public.audit_events
           (school_id, actor_user_id, action, entity_type, entity_id, details)
         SELECT $1, $3, 'guardian_link_request_rejected',
                'guardian_link_request', id,
                jsonb_build_object('guardianUserId', guardian_user_id,
                                   'admissionNumber', admission_number)
           FROM decided
       )
       SELECT id::text AS "requestId", 'rejected' AS status FROM decided`,
      [schoolId, requestId, actorUserId],
    );
    return result.rows[0] ?? null;
  }

  const result = await db.query(
    `WITH decided AS (
       UPDATE public.guardian_link_requests req
          SET status = 'verified',
              student_id = st.id,
              reviewed_by = $3,
              reviewer_role = 'school_admin',
              reviewed_at = now()
         FROM public.students st
        WHERE req.school_id = $1 AND req.id = $2
          AND req.status = 'pending' AND req.expires_at > now()
          AND st.school_id = req.school_id
          AND st.student_status = 'active'
          AND st.admission_number = req.admission_number
          AND lower(trim(st.display_name)) = lower(trim(req.learner_name))
        RETURNING req.id, req.guardian_user_id, req.student_id,
                  req.admission_number
     ), linked AS (
       INSERT INTO public.guardian_student_links
         (school_id, guardian_user_id, student_id, verification_status,
          verified_by, verifier_role, verified_at)
       SELECT $1, guardian_user_id, student_id, 'verified',
              $3, 'school_admin', now()
         FROM decided
       ON CONFLICT (school_id, guardian_user_id, student_id)
       DO UPDATE SET verification_status = 'verified',
                     verified_by = EXCLUDED.verified_by,
                     verifier_role = 'school_admin',
                     verified_at = now()
       RETURNING id
     ), audited AS (
       INSERT INTO public.audit_events
         (school_id, actor_user_id, action, entity_type, entity_id, details)
       SELECT $1, $3, 'guardian_link_request_verified',
              'guardian_link_request', d.id,
              jsonb_build_object('guardianUserId', d.guardian_user_id,
                                 'studentId', d.student_id,
                                 'admissionNumber', d.admission_number)
         FROM decided d JOIN linked l ON true
     )
     SELECT id::text AS "requestId", student_id::text AS "studentId",
            'verified' AS status FROM decided`,
    [schoolId, requestId, actorUserId],
  );
  return result.rows[0] ?? null;
}
