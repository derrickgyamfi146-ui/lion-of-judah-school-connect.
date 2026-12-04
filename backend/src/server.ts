import { createHash, randomBytes, randomUUID } from "node:crypto";
import { AuthenticatedRequestRateLimiter } from "./request-rate-limiter.js";
import { hashAdminActivationCode, requireAdminActivationPepper } from "./admin-activation-code.js";
import { AttendanceInputError, parseAttendanceOperations, submitAttendanceOperations } from "./attendance-sync.js";
import { createServer, type IncomingMessage, type Server, type ServerResponse } from "node:http";
import { AuthenticationError } from "./auth.js";
import { FeeBalanceExceededError, FeePaymentConflictError, FeePaymentInputError, parseFeePaymentOperation, recordFeePayment } from "./fee-payments.js";
import {
  FeePaymentAlreadyReversedError,
  FeePaymentNotFoundError,
  FeePaymentReversalConflictError,
  FeePaymentReversalInputError,
  parseFeePaymentReversalOperation,
  reverseFeePayment,
} from "./fee-payment-reversals.js";
import { createFeeInvoice, FeeInvoiceInputError, parseFeeInvoiceInput } from "./fee-invoices.js";
import { UnknownAccountError, type Queryable, type UserDatabase } from "./database.js";
import { createPendingGuardianLink, decideGuardianLink, listPendingGuardianLinks, parseGuardianLinkInput } from "./guardian-links.js";
import { createGuardianLinkRequest, decideGuardianLinkRequest, listGuardianLinkRequests, parseGuardianLinkRequestInput } from "./guardian-link-requests.js";
import { createGuardianContactRequest, listGuardianContactRequests, parseGuardianContactInput, replyToGuardianContactRequest } from "./guardian-contact.js";

interface Authenticator {
  authenticate(headers: IncomingMessage["headers"]): Promise<string>;
}

interface ApiDependencies {
  authenticator: Authenticator;
  database: UserDatabase;
  adminActivationPepper: string;
  readiness?: () => Promise<boolean>;
}

export class ApiError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

function send(
  response: ServerResponse,
  status: number,
  body: Record<string, unknown>,
  requestId: string,
): void {
  response.writeHead(status, {
    "content-type": "application/json; charset=utf-8",
    "cache-control": "no-store",
    "x-content-type-options": "nosniff",
    "x-frame-options": "DENY",
    "referrer-policy": "no-referrer",
    "content-security-policy": "default-src 'none'; frame-ancestors 'none'; base-uri 'none'",
    "x-request-id": requestId,
  });
  response.end(JSON.stringify({ ...body, requestId }));
}

function isDatabaseConstraintError(error: unknown): boolean {
  if (typeof error !== "object" || error === null || !("code" in error)) return false;
  const code = (error as { code?: unknown }).code;
  return typeof code === "string" && code.startsWith("23");
}


function isUuid(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

function isDateOnly(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00.000Z`);
  return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

async function assertSchoolMembership(
  db: Queryable,
  userId: string,
  schoolId: string,
): Promise<string> {
  const membership = await db.query(
    "SELECT role FROM public.school_memberships WHERE school_id = $1 AND user_id = $2 AND status = 'active'",
    [schoolId, userId],
  );
  const school = await db.query(
    "SELECT 1 FROM public.schools WHERE id = $1 AND status = 'active'",
    [schoolId],
  );
  if (membership.rows.length === 0 || school.rows.length === 0) {
    throw new ApiError(403, "SCHOOL_ACCESS_DENIED", "You do not have active access to this school.");
  }
  return String(membership.rows[0]?.role ?? "");
}

export async function route(
  method: string,
  url: URL,
  identitySubject: string,
  database: UserDatabase,
  adminActivationPepper: string,
  requestBody?: unknown,
): Promise<{ status: number; body: Record<string, unknown> }> {
  if (method === "POST" && url.pathname === "/v1/admin/activation/redeem") {
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
      throw new ApiError(400, "INVALID_ADMIN_ACTIVATION_CODE", "Enter the one-time administrator activation code.");
    }
    const rawCode = (requestBody as Record<string, unknown>).code;
    const code = typeof rawCode === "string" ? rawCode.trim() : "";
    if (!/^\d{8}$/.test(code)) {
      throw new ApiError(400, "INVALID_ADMIN_ACTIVATION_CODE", "The administrator activation code is invalid, expired, or already used.");
    }
    const codeHash = hashAdminActivationCode(code, adminActivationPepper);
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const result = await db.query(
        "SELECT public.redeem_initial_school_admin_activation($1, $2) AS activated",
        [userId, codeHash],
      );
      if (result.rows[0]?.activated !== true) {
        throw new ApiError(403, "ADMIN_ACTIVATION_CODE_REJECTED", "The administrator activation code is invalid, expired, or already used.");
      }
      return { activated: true };
    });
    return { status: 200, body };
  }

  if (method === "GET" && url.pathname === "/v1/me") {
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const result = await db.query(
        `SELECT json_build_object(
                  'user', json_build_object(
                    'id', ua.id::text,
                    'display_name', ua.display_name,
                    'account_active', ua.account_active
                  ),
                  'memberships', COALESCE(
                    json_agg(
                      json_build_object(
                        'id', sm.id::text,
                        'school_id', s.id::text,
                        'school_name', s.name,
                        'role', sm.role,
                        'status', sm.status
                      ) ORDER BY s.name
                    ) FILTER (WHERE s.id IS NOT NULL),
                    '[]'::json
                  )
                ) AS account_context
           FROM public.user_accounts ua
           LEFT JOIN public.school_memberships sm
             ON sm.user_id = ua.id AND sm.status = 'active'
           LEFT JOIN public.schools s
             ON s.id = sm.school_id AND s.status = 'active'
          WHERE ua.id = $1
          GROUP BY ua.id, ua.display_name, ua.account_active`,
        [userId],
      );
      if (!result.rows[0]) throw new ApiError(401, "ACCOUNT_NOT_FOUND", "The account is not available.");
      return result.rows[0].account_context as Record<string, unknown>;
    });
    return { status: 200, body };
  }

  if (method === "POST" && /^\/v1\/schools\/[^/]+\/fees\/invoices$/.test(url.pathname)) {
    const schoolId = url.pathname.split("/")[3]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const input = parseFeeInvoiceInput(requestBody);
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "FEE_INVOICE_CREATE_DENIED", "Only school administrators can issue fee invoices.");
      }
      const activePeriod = await db.query(
        `SELECT 1 AS academic_period_is_active
           FROM public.terms t
           JOIN public.academic_years ay
             ON ay.school_id = t.school_id AND ay.id = t.academic_year_id
          WHERE t.school_id = $1 AND t.id = $2 AND t.academic_year_id = $3
            AND t.archived_at IS NULL AND ay.archived_at IS NULL
          LIMIT 1`,
        [schoolId, input.termId, input.academicYearId],
      );
      if (!activePeriod.rows[0]) {
        throw new ApiError(409, "ACADEMIC_PERIOD_ARCHIVED", "Fee invoices can only be issued for a term in an active academic year.");
      }
      try {
        return await createFeeInvoice(db, schoolId, userId, input);
      } catch (error) {
        if (isDatabaseConstraintError(error)) {
          throw new ApiError(400, "INVALID_FEE_INVOICE_REFERENCE", "Check that the student, academic year and term belong to this school and that the term belongs to the selected academic year.");
        }
        throw error;
      }
    });
    return { status: 201, body };
  }

  const guardianLinkRequestsMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/guardians\/link-requests$/);
  if (method === "GET" && guardianLinkRequestsMatch) {
    const schoolId = guardianLinkRequestsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "guardian" && role !== "school_admin") {
        throw new ApiError(403, "GUARDIAN_LINK_REQUEST_LIST_DENIED", "Only guardians and school administrators can view link requests.");
      }
      return listGuardianLinkRequests(db, schoolId, userId, role === "school_admin");
    });
    return { status: 200, body };
  }
  if (method === "POST" && guardianLinkRequestsMatch) {
    const schoolId = guardianLinkRequestsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    let input;
    try { input = parseGuardianLinkRequestInput(requestBody); }
    catch (error) { throw new ApiError(400, "INVALID_GUARDIAN_LINK_REQUEST", error instanceof Error ? error.message : "The child link request is invalid."); }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "guardian") throw new ApiError(403, "GUARDIAN_LINK_REQUEST_CREATE_DENIED", "Only an active guardian account can request a child link.");
      await createGuardianLinkRequest(db, schoolId, userId, input);
      return { message: "Your request has been sent to the school for checking. Child records remain hidden until the school approves it." };
    });
    return { status: 201, body };
  }
  const guardianLinkRequestDecisionMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/guardians\/link-requests\/([^/]+)$/);
  if (method === "PATCH" && guardianLinkRequestDecisionMatch) {
    const schoolId = guardianLinkRequestDecisionMatch[1]!;
    const requestId = guardianLinkRequestDecisionMatch[2]!;
    if (!isUuid(schoolId) || !isUuid(requestId)) throw new ApiError(400, "INVALID_GUARDIAN_LINK_REQUEST_ID", "The school or request ID is invalid.");
    const decision = typeof requestBody === "object" && requestBody !== null && !Array.isArray(requestBody)
      ? (requestBody as Record<string, unknown>).decision : undefined;
    if (decision !== "verified" && decision !== "rejected") {
      throw new ApiError(400, "INVALID_GUARDIAN_LINK_REQUEST_DECISION", "Decision must be verified or rejected.");
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "GUARDIAN_LINK_REQUEST_REVIEW_DENIED", "Only school administrators can review child link requests.");
      const result = await decideGuardianLinkRequest(db, schoolId, userId, requestId, decision);
      if (!result) throw new ApiError(409, "GUARDIAN_LINK_REQUEST_NOT_VERIFIABLE", "The request may have expired, already been reviewed, or the details do not exactly match an active school record.");
      return result;
    });
    return { status: 200, body };
  }

  const guardianContactMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/contact-requests$/);
  if (method === "GET" && guardianContactMatch) {
    const schoolId = guardianContactMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "guardian" && role !== "school_admin") {
        throw new ApiError(403, "CONTACT_REQUEST_LIST_DENIED", "Only guardians and school administrators can view contact requests.");
      }
      return listGuardianContactRequests(db, schoolId, userId, role === "school_admin");
    });
    return { status: 200, body };
  }
  if (method === "POST" && guardianContactMatch) {
    const schoolId = guardianContactMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    let input;
    try { input = parseGuardianContactInput(requestBody); }
    catch (error) { throw new ApiError(400, "INVALID_GUARDIAN_CONTACT", error instanceof Error ? error.message : "The contact request is invalid."); }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "guardian") throw new ApiError(403, "CONTACT_REQUEST_CREATE_DENIED", "Only guardians can send a parent contact request.");
      try {
        return await createGuardianContactRequest(db, schoolId, userId, input);
      } catch (error) {
        if (error instanceof Error && error.message.includes("not verified")) {
          throw new ApiError(403, "CONTACT_CHILD_NOT_VERIFIED", error.message);
        }
        throw error;
      }
    });
    return { status: 201, body };
  }
  const guardianContactReplyMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/contact-requests\/([^/]+)$/);
  if (method === "PATCH" && guardianContactReplyMatch) {
    const schoolId = guardianContactReplyMatch[1]!;
    const requestId = guardianContactReplyMatch[2]!;
    if (!isUuid(schoolId) || !isUuid(requestId)) throw new ApiError(400, "INVALID_CONTACT_REQUEST_ID", "The school or request ID is invalid.");
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
      throw new ApiError(400, "INVALID_CONTACT_REPLY", "Provide a school reply.");
    }
    const input = requestBody as Record<string, unknown>;
    const staffReply = typeof input.staffReply === "string" ? input.staffReply.trim() : "";
    const status = input.status === "closed" ? "closed" : input.status === "responded" ? "responded" : null;
    if (!staffReply || staffReply.length > 4000 || !status) {
      throw new ApiError(400, "INVALID_CONTACT_REPLY", "Reply must be 1–4000 characters and status must be responded or closed.");
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "CONTACT_REQUEST_REPLY_DENIED", "Only school administrators can reply to parent contact requests.");
      const result = await replyToGuardianContactRequest(db, schoolId, requestId, userId, staffReply, status);
      if (!result) throw new ApiError(404, "CONTACT_REQUEST_NOT_FOUND", "The contact request was not found in this school.");
      return result;
    });
    return { status: 200, body };
  }

  const guardianDirectoryMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/guardians\/directory$/);
  if (method === "GET" && guardianDirectoryMatch) {
    const schoolId = guardianDirectoryMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "GUARDIAN_DIRECTORY_ACCESS_DENIED", "Only school administrators can load the guardian directory.");
      const result = await db.query(
        "SELECT user_id::text AS id, display_name AS \"displayName\" FROM public.list_school_guardians($1) ORDER BY display_name, user_id",
        [schoolId],
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const guardianLinksMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/guardians\/links$/);
  if (method === "GET" && guardianLinksMatch) {
    const schoolId = guardianLinksMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "GUARDIAN_LINK_LIST_DENIED", "Only school administrators can review guardian link requests.");
      return listPendingGuardianLinks(db, schoolId);
    });
    return { status: 200, body };
  }
  if (method === "POST" && guardianLinksMatch) {
    const schoolId = guardianLinksMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    let input;
    try { input = parseGuardianLinkInput(requestBody); }
    catch (error) { throw new ApiError(400, "INVALID_GUARDIAN_LINK", error instanceof Error ? error.message : "The guardian link request is invalid."); }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "GUARDIAN_LINK_CREATE_DENIED", "Only school administrators can create guardian link requests.");
      try { return await createPendingGuardianLink(db, schoolId, userId, input); }
      catch (error) { if (isDatabaseConstraintError(error)) throw new ApiError(409, "GUARDIAN_LINK_CONFLICT", "Check that the guardian and student belong to this school and that this link does not already exist."); throw error; }
    });
    return { status: 201, body };
  }

  const guardianLinkDecisionMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/guardians\/links\/([^/]+)$/);
  if (method === "PATCH" && guardianLinkDecisionMatch) {
    const schoolId = guardianLinkDecisionMatch[1]!;
    const linkId = guardianLinkDecisionMatch[2]!;
    if (!isUuid(schoolId) || !isUuid(linkId)) throw new ApiError(400, "INVALID_GUARDIAN_LINK_ID", "The school or guardian link ID is invalid.");
    const decision = typeof requestBody === "object" && requestBody !== null && !Array.isArray(requestBody) ? (requestBody as Record<string, unknown>).decision : undefined;
    if (decision !== "verified" && decision !== "rejected") throw new ApiError(400, "INVALID_GUARDIAN_LINK_DECISION", "Decision must be verified or rejected.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "GUARDIAN_LINK_VERIFY_DENIED", "Only school administrators can verify or reject guardian links.");
      const result = await decideGuardianLink(db, schoolId, userId, linkId, decision);
      if (!result) throw new ApiError(404, "GUARDIAN_LINK_NOT_FOUND", "The guardian link was not found in this school.");
      return result;
    });
    return { status: 200, body };
  }
  const guardianChildrenMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/guardians\/children$/);
  if (method === "GET" && guardianChildrenMatch) {
    const schoolId = guardianChildrenMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "guardian") {
        throw new ApiError(403, "GUARDIAN_CHILD_ACCESS_DENIED", "Only a guardian can view linked children.");
      }
      const result = await db.query(
        `SELECT st.id::text AS "studentId",
                st.display_name AS "studentName",
                st.admission_number AS "admissionNumber"
           FROM public.guardian_student_links gsl
           JOIN public.students st
             ON st.school_id = gsl.school_id AND st.id = gsl.student_id
          WHERE gsl.school_id = $1
            AND gsl.guardian_user_id = $2
            AND gsl.verification_status = 'verified'
          ORDER BY st.display_name, st.id`,
        [schoolId, userId],
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const announcementsMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/announcements$/);
  if (method === "GET" && announcementsMatch) {
    const schoolId = announcementsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const classId = url.searchParams.get("classId");
    if (classId && !isUuid(classId)) throw new ApiError(400, "INVALID_CLASS_ID", "The class ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (!["school_admin", "teacher", "guardian", "staff", "student"].includes(role)) {
        throw new ApiError(403, "ANNOUNCEMENT_ACCESS_DENIED", "You do not have permission to view announcements.");
      }
      const values: unknown[] = [schoolId, userId, role];
      const classFilter = classId ? (values.push(classId), " AND class_id = $4") : "";
      const result = await db.query(
        `SELECT id::text AS id, class_id::text AS "classId", title, body,
                published_at AS "publishedAt"
           FROM public.school_announcements
          WHERE school_id = $1
            AND (
              $3 IN ('school_admin', 'teacher', 'staff')
              OR (
                $3 = 'guardian'
                AND (
                  class_id IS NULL
                  OR EXISTS (
                    SELECT 1
                      FROM public.guardian_student_links gsl
                      JOIN public.students st
                        ON st.school_id = gsl.school_id AND st.id = gsl.student_id
                     WHERE gsl.school_id = $1
                       AND gsl.guardian_user_id = $2
                       AND gsl.verification_status = 'verified'
                       AND st.student_status = 'active'
                       AND st.class_id = public.school_announcements.class_id
                  )
                )
              )
              OR (
                $3 = 'student'
                AND (
                  class_id IS NULL
                  OR EXISTS (
                    SELECT 1
                      FROM public.students st
                     WHERE st.school_id = $1
                       AND st.class_id = public.school_announcements.class_id
                       AND public.is_linked_student(st.school_id, st.id)
                  )
                )
              )
            )${classFilter}
          ORDER BY published_at DESC, id DESC
          LIMIT 100`,
        values,
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const announcementPostMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/announcements$/);
  if (method === "POST" && announcementPostMatch) {
    const schoolId = announcementPostMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) throw new ApiError(400, "INVALID_ANNOUNCEMENT", "Provide an announcement object.");
    const input = requestBody as Record<string, unknown>;
    const title = typeof input.title === "string" ? input.title.trim() : "";
    const bodyText = typeof input.body === "string" ? input.body.trim() : "";
    const classId = input.classId === undefined || input.classId === null ? null : input.classId;
    if (!title || title.length > 180 || !bodyText || bodyText.length > 8000 || (classId !== null && (typeof classId !== "string" || !isUuid(classId)))) {
      throw new ApiError(400, "INVALID_ANNOUNCEMENT", "Title must be 1–180 characters, body 1–8000 characters, and classId must be a valid class ID or null.");
    }
    const result = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && !(role === "teacher" && classId !== null)) throw new ApiError(403, "ANNOUNCEMENT_CREATE_DENIED", "Only administrators can publish school-wide notices; teachers may publish to assigned classes.");
      try {
        const inserted = await db.query(
          `INSERT INTO public.school_announcements (school_id, class_id, title, body, created_by)
           VALUES ($1, $2, $3, $4, $5)
           RETURNING id::text AS id, class_id::text AS "classId", title, body, published_at AS "publishedAt"`,
          [schoolId, classId, title, bodyText, userId],
        );
        return inserted.rows[0] ?? {};
      } catch (error) {
        if (isDatabaseConstraintError(error)) throw new ApiError(400, "INVALID_ANNOUNCEMENT_CLASS", "The selected class does not belong to this school or you are not assigned to it.");
        throw error;
      }
    });
    return { status: 201, body: result as Record<string, unknown> };
  }

  const homeworkMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/homework$/);
  if (method === "GET" && homeworkMatch) {
    const schoolId = homeworkMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const classId = url.searchParams.get("classId");
    if (classId && !isUuid(classId)) throw new ApiError(400, "INVALID_CLASS_ID", "The class ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (!["school_admin", "teacher", "guardian", "student"].includes(role)) {
        throw new ApiError(403, "HOMEWORK_ACCESS_DENIED", "You do not have permission to view homework.");
      }
      const values: unknown[] = [schoolId, userId, role];
      const classFilter = classId ? (values.push(classId), " AND class_id = $4") : "";
      const result = await db.query(
        `SELECT id::text AS id, class_id::text AS "classId", title,
                instructions, due_date::text AS "dueDate",
                published_at AS "publishedAt"
           FROM public.class_homework
          WHERE school_id = $1
            AND (
              $3 IN ('school_admin', 'teacher')
              OR (
                $3 = 'guardian'
                AND EXISTS (
                  SELECT 1
                    FROM public.guardian_student_links gsl
                    JOIN public.students st
                      ON st.school_id = gsl.school_id AND st.id = gsl.student_id
                   WHERE gsl.school_id = $1
                     AND gsl.guardian_user_id = $2
                     AND gsl.verification_status = 'verified'
                     AND st.student_status = 'active'
                     AND st.class_id = public.class_homework.class_id
                )
              )
              OR (
                $3 = 'student'
                AND EXISTS (
                  SELECT 1
                    FROM public.students st
                   WHERE st.school_id = $1
                     AND st.class_id = public.class_homework.class_id
                     AND public.is_linked_student(st.school_id, st.id)
                )
              )
            )${classFilter}
          ORDER BY published_at DESC, id DESC
          LIMIT 100`,
        values,
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const homeworkPostMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/homework$/);
  if (method === "POST" && homeworkPostMatch) {
    const schoolId = homeworkPostMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) throw new ApiError(400, "INVALID_HOMEWORK", "Provide a homework object.");
    const input = requestBody as Record<string, unknown>;
    const classId = input.classId;
    const title = typeof input.title === "string" ? input.title.trim() : "";
    const instructions = typeof input.instructions === "string" ? input.instructions.trim() : "";
    const dueDate = input.dueDate === undefined || input.dueDate === null ? null : input.dueDate;
    if (typeof classId !== "string" || !isUuid(classId) || !title || title.length > 180 || !instructions || instructions.length > 8000 || (dueDate !== null && (typeof dueDate !== "string" || !isDateOnly(dueDate)))) {
      throw new ApiError(400, "INVALID_HOMEWORK", "Provide a valid class ID, a 1–180 character title, 1–8000 character instructions, and an optional valid due date.");
    }
    const result = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && role !== "teacher") throw new ApiError(403, "HOMEWORK_CREATE_DENIED", "Only school administrators and teachers can publish homework.");
      try {
        const inserted = await db.query(
          `INSERT INTO public.class_homework (school_id, class_id, title, instructions, due_date, created_by)
           VALUES ($1, $2, $3, $4, $5, $6)
           RETURNING id::text AS id, class_id::text AS "classId", title, instructions,
                     due_date::text AS "dueDate", published_at AS "publishedAt"`,
          [schoolId, classId, title, instructions, dueDate, userId],
        );
        return inserted.rows[0] ?? {};
      } catch (error) {
        if (isDatabaseConstraintError(error)) throw new ApiError(400, "INVALID_HOMEWORK_CLASS", "The selected class does not belong to this school or you are not assigned to it.");
        throw error;
      }
    });
    return { status: 201, body: result as Record<string, unknown> };
  }

  const feeInvoicesMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/fees\/invoices$/);
  if (method === "GET" && feeInvoicesMatch) {
    const schoolId = feeInvoicesMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const studentId = url.searchParams.get("studentId");
    if (studentId && !isUuid(studentId)) throw new ApiError(400, "INVALID_STUDENT_ID", "The student ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && role !== "guardian") {
        throw new ApiError(403, "FEE_ACCESS_DENIED", "Only school administrators and verified guardians can view fee invoices.");
      }
      const values: unknown[] = [schoolId];
      const filters = ["fi.school_id = $1"];
      if (studentId) {
        values.push(studentId);
        filters.push("fi.student_id = $" + values.length);
      }
      if (role === "guardian") filters.push("fi.invoice_status = 'issued'");
      const result = await db.query(
        `SELECT fi.id::text AS "invoiceId", fi.invoice_number AS "invoiceNumber",
                fi.student_id::text AS "studentId", st.display_name AS "studentName",
                fi.academic_year_id::text AS "academicYearId", fi.term_id::text AS "termId",
                fi.description, fi.amount_due_pesewas::text AS "amountDuePesewas",
                COALESCE(sum(fp.amount_paid_pesewas - COALESCE(fpr.amount_reversed_pesewas, 0)), 0)::text AS "amountPaidPesewas",
                (fi.amount_due_pesewas - COALESCE(sum(fp.amount_paid_pesewas - COALESCE(fpr.amount_reversed_pesewas, 0)), 0))::text AS "balancePesewas",
                fi.currency, fi.due_date::text AS "dueDate", fi.invoice_status AS status
           FROM public.fee_invoices fi
           JOIN public.students st ON st.school_id = fi.school_id AND st.id = fi.student_id
           LEFT JOIN public.fee_payments fp
             ON fp.school_id = fi.school_id AND fp.invoice_id = fi.id
           LEFT JOIN public.fee_payment_reversals fpr
             ON fpr.school_id = fp.school_id AND fpr.payment_id = fp.id
          WHERE ${filters.join(" AND ")}
          GROUP BY fi.id, st.display_name
          ORDER BY fi.created_at DESC, fi.id DESC`,
        values,
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }


  const feePaymentsMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/fees\/payments$/);
  if (method === "GET" && feePaymentsMatch) {
    const schoolId = feePaymentsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const rawLimit = url.searchParams.get("limit");
    const limit = rawLimit === null ? 50 : Number(rawLimit);
    if (!Number.isInteger(limit) || limit < 1 || limit > 100) {
      throw new ApiError(400, "INVALID_PAGE_LIMIT", "The payment list limit must be between 1 and 100.");
    }
    const rawCursor = url.searchParams.get("cursor");
    let cursorTime: string | null = null;
    let cursorId: string | null = null;
    if (rawCursor !== null) {
      const separator = rawCursor.lastIndexOf("|");
      if (separator <= 0) {
        throw new ApiError(400, "INVALID_PAGE_CURSOR", "The payment list cursor is invalid.");
      }
      const time = rawCursor.slice(0, separator);
      const id = rawCursor.slice(separator + 1);
      const parsedTime = new Date(time);
      if (!Number.isFinite(parsedTime.getTime()) || parsedTime.toISOString() !== time || !isUuid(id)) {
        throw new ApiError(400, "INVALID_PAGE_CURSOR", "The payment list cursor is invalid.");
      }
      cursorTime = time;
      cursorId = id;
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "FEE_PAYMENT_ACCESS_DENIED", "Only school administrators can review recorded payments.");
      }
      const values: unknown[] = [schoolId];
      const filters = ["fp.school_id = $1"];
      if (cursorTime !== null && cursorId !== null) {
        values.push(cursorTime, cursorId);
        filters.push("(fp.server_created_at, fp.id) < ($2::timestamptz, $3::uuid)");
      }
      values.push(limit + 1);
      const result = await db.query(
        `SELECT fp.id::text AS "paymentId",
                fp.invoice_id::text AS "invoiceId",
                fi.invoice_number AS "invoiceNumber",
                fp.student_id::text AS "studentId",
                st.display_name AS "studentName",
                fp.amount_paid_pesewas::text AS "amountPaidPesewas",
                fp.payment_method AS "paymentMethod",
                fp.receipt_number AS "receiptNumber",
                fp.reference_note AS "referenceNote",
                fp.received_at_device AS "receivedAtDevice",
                fp.server_created_at AS "serverCreatedAt",
                fpr.id::text AS "reversalId",
                fpr.amount_reversed_pesewas::text AS "amountReversedPesewas",
                fpr.reason AS "reversalReason",
                fpr.server_created_at AS "reversedAt",
                (fpr.id IS NOT NULL) AS "isReversed"
           FROM public.fee_payments fp
           JOIN public.fee_invoices fi
             ON fi.school_id = fp.school_id AND fi.id = fp.invoice_id
           JOIN public.students st
             ON st.school_id = fp.school_id AND st.id = fp.student_id
           LEFT JOIN public.fee_payment_reversals fpr
             ON fpr.school_id = fp.school_id AND fpr.payment_id = fp.id
          WHERE ${filters.join(" AND ")}
          ORDER BY fp.server_created_at DESC, fp.id DESC
          LIMIT ${values.length}`,
        values,
      );
      const hasMore = result.rows.length > limit;
      const items = hasMore ? result.rows.slice(0, limit) : result.rows;
      const last = items[items.length - 1];
      const nextCursor = hasMore && last
        ? `${new Date(last.serverCreatedAt as string | Date).toISOString()}|${String(last.paymentId)}`
        : null;
      return { items, nextCursor };
    });
    return { status: 200, body };
  }

  const feePaymentReversalMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/fees\/payments\/([^/]+)\/reversals$/);
  if (method === "POST" && feePaymentReversalMatch) {
    const schoolId = feePaymentReversalMatch[1]!;
    const paymentId = feePaymentReversalMatch[2]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (!isUuid(paymentId)) throw new ApiError(400, "INVALID_PAYMENT_ID", "The payment ID is invalid.");
    const operation = parseFeePaymentReversalOperation(requestBody);
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "FEE_PAYMENT_REVERSAL_DENIED", "Only school administrators can reverse recorded fee payments.");
      }
      try {
        return await reverseFeePayment(db, schoolId, userId, paymentId, operation);
      } catch (error) {
        if (error instanceof FeePaymentReversalInputError) {
          throw new ApiError(400, "INVALID_FEE_PAYMENT_REVERSAL", error.message);
        }
        if (error instanceof FeePaymentNotFoundError) {
          throw new ApiError(404, "FEE_PAYMENT_NOT_FOUND", error.message);
        }
        if (error instanceof FeePaymentAlreadyReversedError) {
          throw new ApiError(409, "FEE_PAYMENT_ALREADY_REVERSED", error.message);
        }
        if (error instanceof FeePaymentReversalConflictError) {
          throw new ApiError(409, "FEE_PAYMENT_REVERSAL_CONFLICT", error.message);
        }
        throw error;
      }
    });
    return { status: 200, body };
  }

  const feePaymentMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/fees\/payments\/sync$/);
  if (method === "POST" && feePaymentMatch) {
    const schoolId = feePaymentMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const operation = parseFeePaymentOperation(requestBody);
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "FEE_PAYMENT_ACCESS_DENIED", "Only school administrators can record fee payments.");
      }
      return recordFeePayment(db, schoolId, userId, operation);
    });
    return { status: 200, body };
  }

  const studentResultsPostMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/results$/);
  if (method === "POST" && studentResultsPostMatch) {
    const schoolId = studentResultsPostMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
      throw new ApiError(400, "INVALID_RESULT", "Provide a student result object.");
    }
    const input = requestBody as Record<string, unknown>;
    const studentId = typeof input.studentId === "string" ? input.studentId : "";
    const classId = typeof input.classId === "string" ? input.classId : "";
    const subjectId = typeof input.subjectId === "string" ? input.subjectId : "";
    const termId = typeof input.termId === "string" ? input.termId : "";
    const assessmentName = typeof input.assessmentName === "string" ? input.assessmentName.trim() : "";
    const teacherComment = typeof input.teacherComment === "string" ? input.teacherComment.trim() : "";
    const score = typeof input.score === "number" ? input.score : Number.NaN;
    const maximumScore = typeof input.maximumScore === "number" ? input.maximumScore : Number.NaN;
    const resultStatus = input.status === undefined ? "draft" : input.status;
    const operationId = input.operationId === undefined ? randomUUID() : typeof input.operationId === "string" ? input.operationId : "";
    if (!isUuid(operationId)
        || ![studentId, classId, subjectId, termId].every(isUuid)
        || !assessmentName || assessmentName.length > 180
        || teacherComment.length > 2000
        || !Number.isFinite(score) || !Number.isFinite(maximumScore)
        || score < 0 || maximumScore <= 0 || score > maximumScore
        || !["draft", "published"].includes(String(resultStatus))) {
      throw new ApiError(400, "INVALID_RESULT", "Check the student, class, subject, term, assessment, score and publication status.");
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && role !== "teacher") {
        throw new ApiError(403, "RESULT_CREATE_DENIED", "Only school administrators and assigned teachers can enter results.");
      }
      const activePeriod = await db.query(
        `SELECT 1 AS academic_period_is_active
           FROM public.terms t
           JOIN public.academic_years ay
             ON ay.school_id = t.school_id AND ay.id = t.academic_year_id
           JOIN public.school_classes sc
             ON sc.school_id = t.school_id AND sc.id = $3
            AND sc.academic_year_id = t.academic_year_id AND sc.is_active = true
           JOIN public.subjects sub
             ON sub.school_id = t.school_id AND sub.id = $4 AND sub.is_active = true
           JOIN public.students st
             ON st.school_id = t.school_id AND st.id = $2 AND st.class_id = sc.id
          WHERE t.school_id = $1 AND t.id = $5
            AND t.archived_at IS NULL AND ay.archived_at IS NULL
          LIMIT 1`,
        [schoolId, studentId, classId, subjectId, termId],
      );
      if (!activePeriod.rows[0]) {
        throw new ApiError(409, "ACADEMIC_RECORD_INACTIVE", "Results can only be entered for an active term, academic year, class, subject and student-class relationship.");
      }
      try {
        const inserted = await db.query(
          `INSERT INTO public.student_results
             (school_id, student_id, class_id, subject_id, term_id,
              assessment_name, score, maximum_score, teacher_comment,
              result_status, recorded_by, published_at, operation_id)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,
                   CASE WHEN $10 = 'published' THEN now() ELSE NULL END,$12)
           ON CONFLICT (school_id, operation_id) DO NOTHING
           RETURNING id::text AS id, student_id::text AS "studentId",
                     class_id::text AS "classId", subject_id::text AS "subjectId",
                     term_id::text AS "termId", assessment_name AS "assessmentName",
                     score::text AS score, maximum_score::text AS "maximumScore",
                     teacher_comment AS "teacherComment", result_status AS status,
                     published_at AS "publishedAt", operation_id::text AS "operationId"`,
          [schoolId, studentId, classId, subjectId, termId, assessmentName,
            score, maximumScore, teacherComment, resultStatus, userId, operationId],
        );
        if (inserted.rows[0]) return inserted.rows[0];
        const existing = await db.query(
          `SELECT id::text AS id, student_id::text AS "studentId",
                  class_id::text AS "classId", subject_id::text AS "subjectId",
                  term_id::text AS "termId", assessment_name AS "assessmentName",
                  score::text AS score, maximum_score::text AS "maximumScore",
                  teacher_comment AS "teacherComment", result_status AS status,
                  published_at AS "publishedAt", operation_id::text AS "operationId",
                  recorded_by::text AS "recordedBy"
             FROM public.student_results
            WHERE school_id = $1 AND operation_id = $2
            LIMIT 1`,
          [schoolId, operationId],
        );
        const prior = existing.rows[0];
        if (!prior || prior.recordedBy !== userId
            || prior.studentId !== studentId || prior.classId !== classId
            || prior.subjectId !== subjectId || prior.termId !== termId
            || prior.assessmentName !== assessmentName
            || Number(prior.score) !== score || Number(prior.maximumScore) !== maximumScore
            || prior.teacherComment !== teacherComment || prior.status !== resultStatus) {
          throw new ApiError(409, "RESULT_OPERATION_CONFLICT", "This saved result operation ID was already used for different result details.");
        }
        return prior;
      } catch (error) {
        if (isDatabaseConstraintError(error)) {
          throw new ApiError(400, "INVALID_RESULT_REFERENCE", "The student, class, subject or term is not valid for this school, or you are not assigned to this class and subject.");
        }
        throw error;
      }
    });
    return { status: 201, body: body as Record<string, unknown> };
  }

  const studentResultUpdateMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/results\/([^/]+)$/);
  if (method === "PATCH" && studentResultUpdateMatch) {
    const schoolId = studentResultUpdateMatch[1]!;
    const resultId = studentResultUpdateMatch[2]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (!isUuid(resultId)) throw new ApiError(400, "INVALID_RESULT_ID", "The result ID is invalid.");
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
      throw new ApiError(400, "INVALID_RESULT", "Provide the updated result fields.");
    }
    const input = requestBody as Record<string, unknown>;
    const assessmentName = typeof input.assessmentName === "string" ? input.assessmentName.trim() : "";
    const teacherComment = typeof input.teacherComment === "string" ? input.teacherComment.trim() : "";
    const score = typeof input.score === "number" ? input.score : Number.NaN;
    const maximumScore = typeof input.maximumScore === "number" ? input.maximumScore : Number.NaN;
    const resultStatus = input.status;
    if (!assessmentName || assessmentName.length > 180 || teacherComment.length > 2000
        || !Number.isFinite(score) || !Number.isFinite(maximumScore)
        || score < 0 || maximumScore <= 0 || score > maximumScore
        || !["draft", "published"].includes(String(resultStatus))) {
      throw new ApiError(400, "INVALID_RESULT", "Check the assessment name, score, maximum score, comment and status.");
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && role !== "teacher") {
        throw new ApiError(403, "RESULT_UPDATE_DENIED", "Only school administrators and assigned teachers can update draft results.");
      }
      const updated = await db.query(
        `UPDATE public.student_results
            SET assessment_name = $3, score = $4, maximum_score = $5,
                teacher_comment = $6, result_status = $7,
                published_at = CASE WHEN $7 = 'published' THEN COALESCE(published_at, now()) ELSE NULL END
          WHERE school_id = $1 AND id = $2 AND result_status = 'draft'
          RETURNING id::text AS id, assessment_name AS "assessmentName",
                    score::text AS score, maximum_score::text AS "maximumScore",
                    teacher_comment AS "teacherComment", result_status AS status,
                    published_at AS "publishedAt"`,
        [schoolId, resultId, assessmentName, score, maximumScore, teacherComment, resultStatus],
      );
      if (!updated.rows[0]) {
        throw new ApiError(404, "DRAFT_RESULT_NOT_FOUND", "This draft is unavailable, may already be published, or you do not have permission to change it.");
      }
      return updated.rows[0];
    });
    return { status: 200, body: body as Record<string, unknown> };
  }

  const studentResultsMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/results$/);
  if (method === "GET" && studentResultsMatch) {
    const schoolId = studentResultsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const studentId = url.searchParams.get("studentId");
    const termId = url.searchParams.get("termId");
    if (studentId && !isUuid(studentId)) throw new ApiError(400, "INVALID_STUDENT_ID", "The student ID is invalid.");
    if (termId && !isUuid(termId)) throw new ApiError(400, "INVALID_TERM_ID", "The term ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (!["school_admin", "teacher", "guardian", "student"].includes(role)) {
        throw new ApiError(403, "RESULTS_ACCESS_DENIED", "You do not have permission to view student results.");
      }
      // Student row-level security limits this query to that student's own
      // published results. Do not require or trust a studentId from the app.
      if (role === "guardian" && !studentId) {
        throw new ApiError(400, "STUDENT_ID_REQUIRED", "Select one of your school-verified children to view published results.");
      }
      const values: unknown[] = [schoolId];
      const filters = ["r.school_id = $1"];
      if (studentId) {
        values.push(studentId);
        filters.push("r.student_id = $" + values.length);
      }
      if (termId) {
        values.push(termId);
        filters.push("r.term_id = $" + values.length);
      }
      const roleParameter = values.length + 1;
      const result = await db.query(
        `SELECT r.id::text AS id, r.student_id::text AS "studentId",
                st.display_name AS "studentName", r.class_id::text AS "classId",
                sub.name AS "subjectName", t.name AS "termName",
                r.assessment_name AS "assessmentName",
                r.score::text AS score, r.maximum_score::text AS "maximumScore",
                r.teacher_comment AS "teacherComment",
                r.result_status AS status, r.published_at AS "publishedAt",
                CASE WHEN ${roleParameter}::text = 'guardian' THEN NULL ELSE r.recorded_by::text END AS "recordedBy"
           FROM public.student_results r
           JOIN public.students st
             ON st.school_id = r.school_id AND st.id = r.student_id
           JOIN public.subjects sub
             ON sub.school_id = r.school_id AND sub.id = r.subject_id
           JOIN public.terms t
             ON t.school_id = r.school_id AND t.id = r.term_id
          WHERE ${filters.join(" AND ")}
          ORDER BY t.start_date DESC, sub.name, r.assessment_name, r.id
          LIMIT 200`,
        [...values, role],
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const resultEntryOptionsMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/results\/options$/);
  if (method === "GET" && resultEntryOptionsMatch) {
    const schoolId = resultEntryOptionsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const requestedClassId = url.searchParams.get("classId");
    if (requestedClassId && !isUuid(requestedClassId)) throw new ApiError(400, "INVALID_CLASS_ID", "The class ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && role !== "teacher") {
        throw new ApiError(403, "RESULT_ENTRY_OPTIONS_DENIED", "Only school administrators and teachers can prepare student results.");
      }
      const classResult = await db.query(
        `SELECT sc.id::text AS id, sc.name, sc.stream_name AS "streamName",
                sc.academic_year_id::text AS "academicYearId"
           FROM public.school_classes sc
          WHERE sc.school_id = $1 AND sc.is_active = true
            AND ($2 = 'school_admin' OR EXISTS (
              SELECT 1 FROM public.teaching_assignments ta
               WHERE ta.school_id = sc.school_id AND ta.class_id = sc.id
                 AND ta.staff_user_id = $3 AND ta.assignment_status = 'active'
                 AND ta.academic_year_id = sc.academic_year_id
            ))
          ORDER BY sc.name, sc.stream_name, sc.id`,
        [schoolId, role, userId],
      );
      const studentValues: unknown[] = [schoolId, role, userId];
      const studentFilters = [
        "st.school_id = $1",
        "st.student_status = 'active'",
        "sc.is_active = true",
        "($2 = 'school_admin' OR EXISTS (SELECT 1 FROM public.teaching_assignments ta WHERE ta.school_id = st.school_id AND ta.class_id = st.class_id AND ta.staff_user_id = $3 AND ta.assignment_status = 'active' AND ta.academic_year_id = sc.academic_year_id))",
      ];
      if (requestedClassId) {
        studentValues.push(requestedClassId);
        studentFilters.push("st.class_id = $4");
      }
      const studentResult = await db.query(
        `SELECT st.id::text AS id, st.class_id::text AS "classId",
                st.display_name AS "displayName", st.admission_number AS "admissionNumber"
           FROM public.students st
           JOIN public.school_classes sc
             ON sc.school_id = st.school_id AND sc.id = st.class_id
          WHERE ${studentFilters.join(" AND ")}
          ORDER BY st.display_name, st.id LIMIT 500`,
        studentValues,
      );
      const subjectResult = await db.query(
        `SELECT DISTINCT sub.id::text AS id, sub.name, sub.code
           FROM public.subjects sub
          WHERE sub.school_id = $1 AND sub.is_active = true
            AND ($2 = 'school_admin' OR EXISTS (
              SELECT 1 FROM public.teaching_assignments ta
               WHERE ta.school_id = sub.school_id AND ta.subject_id = sub.id
                 AND ta.staff_user_id = $3 AND ta.assignment_status = 'active'
            ))
            AND ($4::uuid IS NULL OR EXISTS (
              SELECT 1
                FROM public.teaching_assignments ta
                JOIN public.school_classes sc
                  ON sc.school_id = ta.school_id AND sc.id = ta.class_id
               WHERE ta.school_id = sub.school_id
                 AND ta.subject_id = sub.id
                 AND ta.class_id = $4
                 AND ta.assignment_status = 'active'
                 AND ta.academic_year_id = sc.academic_year_id
                 AND ($2 = 'school_admin' OR ta.staff_user_id = $3)
            ))
          ORDER BY sub.name, sub.id`,
        [schoolId, role, userId, requestedClassId],
      );
      const termResult = await db.query(
        `SELECT t.id::text AS id, t.name, t.start_date::text AS "startDate",
                t.end_date::text AS "endDate", t.academic_year_id::text AS "academicYearId",
                ay.name AS "academicYearName"
           FROM public.terms t
           JOIN public.academic_years ay
             ON ay.school_id = t.school_id AND ay.id = t.academic_year_id
          WHERE t.school_id = $1
            AND t.archived_at IS NULL AND ay.archived_at IS NULL
          ORDER BY t.start_date DESC, t.id DESC LIMIT 50`,
        [schoolId],
      );
      return {
        classes: classResult.rows,
        students: studentResult.rows,
        subjects: subjectResult.rows,
        terms: termResult.rows,
      };
    });
    return { status: 200, body };
  }

  const attendanceListMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/attendance$/);
  if (method === "GET" && attendanceListMatch) {
    const schoolId = attendanceListMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const date = url.searchParams.get("date");
    const classId = url.searchParams.get("classId");
    const studentId = url.searchParams.get("studentId");
    const cursor = url.searchParams.get("cursor");
    const requestedLimit = Number(url.searchParams.get("limit") ?? (date ? "100" : "200"));
    if (date && !isDateOnly(date)) {
      throw new ApiError(400, "INVALID_ATTENDANCE_DATE", "Provide a valid attendance date.");
    }
    if (classId && !isUuid(classId)) {
      throw new ApiError(400, "INVALID_CLASS_ID", "The class ID is invalid.");
    }
    if (studentId && !isUuid(studentId)) {
      throw new ApiError(400, "INVALID_STUDENT_ID", "The student ID is invalid.");
    }
    if (cursor && !isUuid(cursor)) {
      throw new ApiError(400, "INVALID_CURSOR", "The page cursor is invalid.");
    }
    if (!Number.isInteger(requestedLimit) || requestedLimit < 1 || requestedLimit > 200) {
      throw new ApiError(400, "INVALID_LIMIT", "The page limit must be between 1 and 200.");
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (!["school_admin", "teacher", "guardian"].includes(role)) {
        throw new ApiError(403, "ATTENDANCE_ACCESS_DENIED", "You do not have permission to view attendance.");
      }
      if (!date && role !== "guardian") {
        throw new ApiError(400, "INVALID_ATTENDANCE_DATE", "Provide a valid attendance date.");
      }
      if (studentId && role !== "guardian") {
        throw new ApiError(403, "GUARDIAN_ATTENDANCE_ACCESS_DENIED", "Student-specific attendance history is available only to verified guardians.");
      }
      const values: unknown[] = [schoolId];
      const filters = ["school_id = $1"];
      if (date) {
        values.push(date);
        filters.push("attendance_date = $" + values.length);
      }
      if (classId) {
        values.push(classId);
        filters.push("class_id = $" + values.length);
      }
      if (studentId) {
        values.push(studentId);
        filters.push("student_id = $" + values.length);
      }
      if (cursor) {
        values.push(cursor);
        filters.push("id > $" + values.length + "::uuid");
      }
      values.push(requestedLimit + 1);
      const limitPlaceholder = "$" + values.length;
      const order = date ? "id ASC" : "attendance_date DESC, id DESC";
      const result = await db.query(
        `SELECT id::text AS id, student_id::text AS "studentId",
                class_id::text AS "classId", attendance_date::text AS "attendanceDate",
                status, reason, server_created_at AS "serverCreatedAt"
           FROM public.attendance_records
          WHERE ${filters.join(" AND ")}
          ORDER BY ${order}
          LIMIT ${limitPlaceholder}`,
        values,
      );
      const hasMore = result.rows.length > requestedLimit;
      const items = result.rows.slice(0, requestedLimit);
      return {
        items,
        nextCursor: hasMore ? String(items[items.length - 1]?.id) : null,
      };
    });
    return { status: 200, body };
  }

  const attendanceMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/attendance\/sync$/);
  if (method === "POST" && attendanceMatch) {
    const schoolId = attendanceMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const operations = parseAttendanceOperations(requestBody);
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && role !== "teacher") {
        throw new ApiError(403, "ATTENDANCE_ACCESS_DENIED", "Only school administrators and teachers can submit attendance.");
      }
      return submitAttendanceOperations(db, schoolId, userId, role, operations);
    });
    return { status: 200, body };
  }


  const memberInvitationRedeemMatch = url.pathname.match(/^\/v1\/member-invitations\/redeem$/);
  if (method === "POST" && memberInvitationRedeemMatch) {
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
      throw new ApiError(400, "INVALID_MEMBER_INVITATION", "Enter the invitation code supplied by the school.");
    }
    const rawCode = (requestBody as Record<string, unknown>).code;
    const code = typeof rawCode === "string" ? rawCode.trim() : "";
    if (!/^[A-Za-z0-9_-]{43}$/.test(code)) {
      throw new ApiError(400, "INVALID_MEMBER_INVITATION", "The invitation is invalid, expired, or already used.");
    }
    const codeHash = createHash("sha256").update(code, "utf8").digest("hex");
    const accepted = await database.withIdentity(async (db) => {
      const result = await db.query(
        "SELECT public.redeem_school_member_invitation($1, $2) AS accepted",
        [identitySubject, codeHash],
      );
      return result.rows[0]?.accepted === true;
    });
    if (!accepted) {
      throw new ApiError(403, "MEMBER_INVITATION_REJECTED", "The invitation is invalid, expired, already used, or not available for this account.");
    }
    return { status: 200, body: { accepted: true } };
  }

  const memberInvitationsMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/member-invitations$/);
  if (memberInvitationsMatch) {
    const schoolId = memberInvitationsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");

    if (method === "GET") {
      const body = await database.withUser(identitySubject, async (db, userId) => {
        const role = await assertSchoolMembership(db, userId, schoolId);
        if (role !== "school_admin") {
          throw new ApiError(403, "SCHOOL_INVITATION_LIST_DENIED", "Only school administrators can view invitations.");
        }
        const result = await db.query(
          `SELECT invitation_id::text AS id, display_name AS "displayName",
                  role, staff_number AS "staffNumber", expires_at AS "expiresAt",
                  accepted_at AS "acceptedAt", revoked_at AS "revokedAt",
                  created_at AS "createdAt"
             FROM public.list_school_member_invitations($1)`,
          [schoolId],
        );
        return { items: result.rows };
      });
      return { status: 200, body };
    }

    if (method === "POST") {
      if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
        throw new ApiError(400, "INVALID_MEMBER_INVITATION", "Provide the member name and role.");
      }
      const input = requestBody as Record<string, unknown>;
      const allowedKeys = ["displayName", "role", "staffNumber"];
      if (Object.keys(input).some((key) => !allowedKeys.includes(key))) {
        throw new ApiError(400, "INVALID_MEMBER_INVITATION", "The invitation contains unsupported fields.");
      }
      const displayName = typeof input.displayName === "string" ? input.displayName.trim().replace(/\s+/g, " ") : "";
      const role = input.role;
      const staffNumber = typeof input.staffNumber === "string" ? input.staffNumber.trim() : "";
      if (displayName.length < 1 || displayName.length > 160 ||
          (role !== "teacher" && role !== "guardian" && role !== "staff") ||
          ((role === "teacher" || role === "staff") && (staffNumber.length < 1 || staffNumber.length > 40)) ||
          (role === "guardian" && staffNumber.length > 0)) {
        throw new ApiError(400, "INVALID_MEMBER_INVITATION", "Check the name, role and staff number. Teachers and staff need a staff number; guardians do not.");
      }

      const code = randomBytes(32).toString("base64url");
      const codeHash = createHash("sha256").update(code, "utf8").digest("hex");
      const body = await database.withUser(identitySubject, async (db, userId) => {
        const memberRole = await assertSchoolMembership(db, userId, schoolId);
        if (memberRole !== "school_admin") {
          throw new ApiError(403, "SCHOOL_INVITATION_CREATE_DENIED", "Only school administrators can invite school members.");
        }
        const result = await db.query(
          `SELECT invitation_id::text AS "invitationId", expires_at AS "expiresAt"
             FROM public.issue_school_member_invitation($1, $2, $3, $4, $5, $6)`,
          [schoolId, userId, displayName, role, role === "guardian" ? null : staffNumber, codeHash],
        );
        if (!result.rows[0]) {
          throw new ApiError(500, "SCHOOL_INVITATION_NOT_CREATED", "The school invitation could not be created.");
        }
        return {
          invitationId: String(result.rows[0].invitationId),
          displayName,
          role,
          code,
          expiresAt: result.rows[0].expiresAt,
          oneTimeCode: true,
        };
      });
      return { status: 201, body };
    }
  }

  const memberInvitationMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/member-invitations\/([^/]+)$/);
  if (method === "PATCH" && memberInvitationMatch) {
    const schoolId = memberInvitationMatch[1]!;
    const invitationId = memberInvitationMatch[2]!;
    if (!isUuid(schoolId) || !isUuid(invitationId)) {
      throw new ApiError(400, "INVALID_MEMBER_INVITATION_ID", "The school or invitation ID is invalid.");
    }
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
      throw new ApiError(400, "INVALID_MEMBER_INVITATION", "Provide the invitation status.");
    }
    const input = requestBody as Record<string, unknown>;
    if (Object.keys(input).length !== 1 || input.status !== "revoked") {
      throw new ApiError(400, "INVALID_MEMBER_INVITATION", "Only pending invitations can be revoked.");
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "SCHOOL_INVITATION_REVOKE_DENIED", "Only school administrators can revoke invitations.");
      }
      const result = await db.query(
        "SELECT public.revoke_school_member_invitation($1, $2, $3) AS revoked",
        [schoolId, invitationId, userId],
      );
      if (result.rows[0]?.revoked !== true) {
        throw new ApiError(409, "SCHOOL_INVITATION_NOT_REVOCABLE", "The invitation may have expired, already been accepted, or already been revoked.");
      }
      return { invitationId, status: "revoked" };
    });
    return { status: 200, body };
  }

  const membersListMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/members$/);
  if (method === "GET" && membersListMatch) {
    const schoolId = membersListMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "SCHOOL_MEMBER_LIST_DENIED", "Only school administrators can view school membership status.");
      }
      const result = await db.query(
        `SELECT user_id::text AS id, display_name AS "displayName",
                role, membership_status AS status, account_active AS "accountActive"
           FROM public.list_school_members($1)
          ORDER BY display_name, user_id`,
        [schoolId],
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const memberStatusMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/members\/([^/]+)$/);
  if (method === "PATCH" && memberStatusMatch) {
    const schoolId = memberStatusMatch[1]!;
    const memberUserId = memberStatusMatch[2]!;
    if (!isUuid(schoolId) || !isUuid(memberUserId)) {
      throw new ApiError(400, "INVALID_SCHOOL_MEMBER_ID", "The school or member ID is invalid.");
    }
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
      throw new ApiError(400, "INVALID_SCHOOL_MEMBER_STATUS", "Provide a member status.");
    }
    const input = requestBody as Record<string, unknown>;
    if (Object.keys(input).length !== 1 || (input.status !== "suspended" && input.status !== "revoked")) {
      throw new ApiError(400, "INVALID_SCHOOL_MEMBER_STATUS", "Status must be suspended or revoked; no other fields may be changed.");
    }
    const status = input.status as "suspended" | "revoked";
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "SCHOOL_MEMBER_STATUS_UPDATE_DENIED", "Only school administrators can suspend or revoke school memberships.");
      }
      if (memberUserId === userId) {
        throw new ApiError(409, "SELF_MEMBERSHIP_CHANGE_DENIED", "You cannot suspend or revoke your own school administrator membership.");
      }

      // Serialize changes per school so simultaneous admin actions cannot
      // each suspend a different administrator and leave none active.
      await db.query(
        "SELECT pg_advisory_xact_lock(hashtext($1), hashtext($2))",
        ["school_member_status", schoolId],
      );
      const target = await db.query(
        `SELECT id::text AS "membershipId", role, status
           FROM public.school_memberships
          WHERE school_id = $1 AND user_id = $2
          FOR UPDATE`,
        [schoolId, memberUserId],
      );
      const member = target.rows[0];
      if (!member) {
        throw new ApiError(404, "SCHOOL_MEMBER_NOT_FOUND", "The member was not found in this school.");
      }
      const previousStatus = String(member.status);
      const memberRole = String(member.role);
      if (previousStatus === "revoked") {
        throw new ApiError(409, "SCHOOL_MEMBER_ALREADY_REVOKED", "A revoked membership cannot be reactivated or changed.");
      }
      if (previousStatus === status) {
        return {
          memberUserId,
          membershipId: String(member.membershipId),
          status,
          previousStatus,
          changed: false,
        };
      }
      if (memberRole === "school_admin" && previousStatus === "active") {
        const countResult = await db.query(
          "SELECT public.active_school_admin_count($1) AS count",
          [schoolId],
        );
        const activeAdmins = Number(countResult.rows[0]?.count ?? 0);
        if (!Number.isInteger(activeAdmins) || activeAdmins <= 1) {
          throw new ApiError(409, "LAST_ACTIVE_SCHOOL_ADMIN", "The school's last active administrator cannot be suspended or revoked.");
        }
      }

      const updated = await db.query(
        `UPDATE public.school_memberships
            SET status = $3
          WHERE school_id = $1 AND user_id = $2
          RETURNING id::text AS "membershipId", status`,
        [schoolId, memberUserId, status],
      );
      if (!updated.rows[0]) {
        throw new ApiError(404, "SCHOOL_MEMBER_NOT_FOUND", "The member was not found in this school.");
      }
      await db.query(
        `INSERT INTO public.audit_events
           (school_id, actor_user_id, action, entity_type, entity_id, details)
         VALUES ($1, $2, 'school_member_status_changed',
                 'school_membership', $3, $4::jsonb)`,
        [
          schoolId,
          userId,
          String(member.membershipId),
          JSON.stringify({ role: memberRole, previousStatus, newStatus: status }),
        ],
      );
      return {
        memberUserId,
        membershipId: String(updated.rows[0].membershipId),
        status,
        previousStatus,
        changed: true,
      };
    });
    return { status: 200, body: body as Record<string, unknown> };
  }

  const teachersMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/teachers$/);
  if (method === "GET" && teachersMatch) {
    const schoolId = teachersMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "TEACHER_LIST_ACCESS_DENIED", "Only school administrators can load the teacher directory.");
      const result = await db.query(
        `SELECT user_id::text AS id, display_name AS "displayName",
                staff_number AS "staffNumber"
           FROM public.list_school_staff($1)
          WHERE role = 'teacher'
            AND membership_status = 'active'
            AND account_active = true
            AND employment_status = 'active'
          ORDER BY display_name, user_id`,
        [schoolId],
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const staffEmploymentStatusMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/staff\/([^/]+)\/employment-status$/);
  if (method === "PATCH" && staffEmploymentStatusMatch) {
    const schoolId = staffEmploymentStatusMatch[1]!;
    const staffUserId = staffEmploymentStatusMatch[2]!;
    if (!isUuid(schoolId) || !isUuid(staffUserId)) {
      throw new ApiError(400, "INVALID_SCHOOL_STAFF_ID", "The school or staff member ID is invalid.");
    }
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
      throw new ApiError(400, "INVALID_STAFF_EMPLOYMENT_STATUS", "Provide a staff employment status.");
    }
    const input = requestBody as Record<string, unknown>;
    if (Object.keys(input).length !== 1 ||
        !["active", "suspended", "left"].includes(String(input.status))) {
      throw new ApiError(400, "INVALID_STAFF_EMPLOYMENT_STATUS", "Status must be active, suspended or left; no other fields may be changed.");
    }
    const status = input.status as "active" | "suspended" | "left";
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "STAFF_EMPLOYMENT_STATUS_UPDATE_DENIED", "Only school administrators can change staff employment status.");
      }

      // Lock the profile row so a concurrent assignment cannot be added while
      // employment is being suspended or ended.
      const target = await db.query(
        `SELECT sp.id::text AS "staffProfileId",
                sp.employment_status AS "employmentStatus",
                sm.role::text AS role
           FROM public.staff_profiles sp
           JOIN public.school_memberships sm
             ON sm.school_id = sp.school_id AND sm.user_id = sp.user_id
          WHERE sp.school_id = $1 AND sp.user_id = $2
            AND sm.role IN ('teacher', 'staff')
          FOR UPDATE OF sp`,
        [schoolId, staffUserId],
      );
      const staff = target.rows[0];
      if (!staff) {
        throw new ApiError(404, "SCHOOL_STAFF_NOT_FOUND", "The staff profile was not found in this school.");
      }
      const previousStatus = String(staff.employmentStatus);
      const staffRole = String(staff.role);
      if (previousStatus === status) {
        return {
          staffUserId,
          staffProfileId: String(staff.staffProfileId),
          employmentStatus: status,
          previousStatus,
          changed: false,
        };
      }

      if (status !== "active" && staffRole === "teacher") {
        const activeAssignments = await db.query(
          `SELECT count(*)::int AS count
             FROM public.teaching_assignments
            WHERE school_id = $1 AND staff_user_id = $2
              AND assignment_status = 'active'`,
          [schoolId, staffUserId],
        );
        const activeCount = Number(activeAssignments.rows[0]?.count ?? 0);
        if (activeCount > 0) {
          throw new ApiError(
            409,
            "ACTIVE_TEACHING_ASSIGNMENTS",
            "Archive this teacher's active class assignments before suspending or ending employment.",
          );
        }
      }

      const updated = await db.query(
        `UPDATE public.staff_profiles
            SET employment_status = $3
          WHERE school_id = $1 AND user_id = $2
          RETURNING id::text AS "staffProfileId",
                    employment_status AS "employmentStatus"`,
        [schoolId, staffUserId, status],
      );
      if (!updated.rows[0]) {
        throw new ApiError(404, "SCHOOL_STAFF_NOT_FOUND", "The staff profile was not found in this school.");
      }
      await db.query(
        `INSERT INTO public.audit_events
           (school_id, actor_user_id, action, entity_type, entity_id, details)
         VALUES ($1, $2, 'staff_employment_status_changed',
                 'staff_profile', $3, $4::jsonb)`,
        [
          schoolId,
          userId,
          String(staff.staffProfileId),
          JSON.stringify({ role: staffRole, previousStatus, newStatus: status }),
        ],
      );
      return {
        staffUserId,
        staffProfileId: String(updated.rows[0].staffProfileId),
        employmentStatus: String(updated.rows[0].employmentStatus),
        previousStatus,
        changed: true,
      };
    });
    return { status: 200, body: body as Record<string, unknown> };
  }

  const staffDirectoryMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/staff$/);
  if (method === "GET" && staffDirectoryMatch) {
    const schoolId = staffDirectoryMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "STAFF_DIRECTORY_ACCESS_DENIED", "Only school administrators can load the staff directory.");
      }
      const result = await db.query(
        `SELECT user_id::text AS id,
                display_name AS "displayName",
                role,
                staff_number AS "staffNumber",
                employment_status AS "employmentStatus",
                membership_status AS "membershipStatus",
                account_active AS "accountActive"
           FROM public.list_school_staff($1)`,
        [schoolId],
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const assignmentStatusMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/teaching-assignments\/([^/]+)$/);
  if (method === "PATCH" && assignmentStatusMatch) {
    const schoolId = assignmentStatusMatch[1]!;
    const assignmentId = assignmentStatusMatch[2]!;
    if (!isUuid(schoolId) || !isUuid(assignmentId)) {
      throw new ApiError(400, "INVALID_TEACHING_ASSIGNMENT_ID", "The school or assignment ID is invalid.");
    }
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
      throw new ApiError(400, "INVALID_TEACHING_ASSIGNMENT_STATUS", "Provide an assignment status.");
    }
    const status = (requestBody as Record<string, unknown>).status;
    if (status !== "active" && status !== "inactive") {
      throw new ApiError(400, "INVALID_TEACHING_ASSIGNMENT_STATUS", "Status must be active or inactive.");
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "TEACHING_ASSIGNMENT_UPDATE_DENIED", "Only school administrators can change teaching assignments.");
      }
      if (status === "active") {
        const assignmentOwner = await db.query(
          `SELECT staff_user_id::text AS "staffUserId"
             FROM public.teaching_assignments
            WHERE school_id = $1 AND id = $2`,
          [schoolId, assignmentId],
        );
        if (!assignmentOwner.rows[0]) {
          throw new ApiError(404, "TEACHING_ASSIGNMENT_NOT_FOUND", "The teaching assignment was not found in this school.");
        }
        const eligibleTeacher = await db.query(
          `SELECT sp.employment_status AS "employmentStatus",
                  sm.status::text AS "membershipStatus"
             FROM public.staff_profiles sp
             JOIN public.school_memberships sm
               ON sm.school_id = sp.school_id AND sm.user_id = sp.user_id
            WHERE sp.school_id = $1 AND sp.user_id = $2
              AND sm.role = 'teacher'
            FOR UPDATE OF sp`,
          [schoolId, String(assignmentOwner.rows[0].staffUserId)],
        );
        const teacher = eligibleTeacher.rows[0];
        if (!teacher || teacher.employmentStatus !== "active" || teacher.membershipStatus !== "active") {
          throw new ApiError(409, "TEACHER_NOT_ACTIVE", "A class assignment can only be reactivated for a teacher with active employment and school access.");
        }
      }
      const updated = await db.query(
        `UPDATE public.teaching_assignments
            SET assignment_status = $3
          WHERE school_id = $1 AND id = $2
          RETURNING id::text AS id, assignment_status AS status`,
        [schoolId, assignmentId, status],
      );
      if (!updated.rows[0]) {
        throw new ApiError(404, "TEACHING_ASSIGNMENT_NOT_FOUND", "The teaching assignment was not found in this school.");
      }
      return updated.rows[0] as Record<string, unknown>;
    });
    return { status: 200, body };
  }

  const assignmentsMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/teaching-assignments$/);
  if ((method === "GET" || method === "POST") && assignmentsMatch) {
    const schoolId = assignmentsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (method === "POST") {
      if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
        throw new ApiError(400, "INVALID_TEACHING_ASSIGNMENT", "Provide a teaching assignment object.");
      }
      const input = requestBody as Record<string, unknown>;
      const staffUserId = input.staffUserId;
      const classId = input.classId;
      const subjectId = input.subjectId;
      const academicYearId = input.academicYearId;
      if (![staffUserId, classId, subjectId, academicYearId].every((value) => typeof value === "string" && isUuid(value))) {
        throw new ApiError(400, "INVALID_TEACHING_ASSIGNMENT", "Provide valid staffUserId, classId, subjectId and academicYearId values.");
      }
      const result = await database.withUser(identitySubject, async (db, userId) => {
        const role = await assertSchoolMembership(db, userId, schoolId);
        if (role !== "school_admin") throw new ApiError(403, "TEACHING_ASSIGNMENT_CREATE_DENIED", "Only school administrators can assign teachers.");
        const eligibleTeacher = await db.query(
          `SELECT sp.employment_status AS "employmentStatus",
                  sm.status::text AS "membershipStatus"
             FROM public.staff_profiles sp
             JOIN public.school_memberships sm
               ON sm.school_id = sp.school_id AND sm.user_id = sp.user_id
            WHERE sp.school_id = $1 AND sp.user_id = $2
              AND sm.role = 'teacher'
            FOR UPDATE OF sp`,
          [schoolId, staffUserId],
        );
        const teacher = eligibleTeacher.rows[0];
        if (!teacher || teacher.employmentStatus !== "active" || teacher.membershipStatus !== "active") {
          throw new ApiError(409, "TEACHER_NOT_ACTIVE", "Only a teacher with active employment and school access can receive a new class assignment.");
        }
        try {
          const inserted = await db.query(
            `INSERT INTO public.teaching_assignments
               (school_id, staff_user_id, class_id, subject_id, academic_year_id)
             VALUES ($1, $2, $3, $4, $5)
             RETURNING id::text AS id, school_id::text AS "schoolId",
                       staff_user_id::text AS "staffUserId",
                       class_id::text AS "classId", subject_id::text AS "subjectId",
                       academic_year_id::text AS "academicYearId",
                       assignment_status AS status`,
            [schoolId, staffUserId, classId, subjectId, academicYearId],
          );
          return inserted.rows[0] ?? {};
        } catch (error) {
          if (isDatabaseConstraintError(error)) throw new ApiError(409, "TEACHING_ASSIGNMENT_CONFLICT", "Check that the teacher, class, subject and academic year belong to this school and that the assignment is not duplicated.");
          throw error;
        }
      });
      return { status: 201, body: result as Record<string, unknown> };
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && role !== "teacher") {
        throw new ApiError(403, "TEACHING_ASSIGNMENT_LIST_DENIED", "Only school administrators and teachers can view teaching assignments.");
      }
      const result = await db.query(
        `SELECT ta.id::text AS id, ta.school_id::text AS "schoolId",
                ta.staff_user_id::text AS "staffUserId",
                ta.class_id::text AS "classId", sc.name AS "className",
                ta.subject_id::text AS "subjectId", sub.name AS "subjectName",
                ta.academic_year_id::text AS "academicYearId",
                ay.name AS "academicYearName", ta.assignment_status AS status
           FROM public.teaching_assignments ta
           JOIN public.school_classes sc
             ON sc.school_id = ta.school_id AND sc.id = ta.class_id
           JOIN public.subjects sub
             ON sub.school_id = ta.school_id AND sub.id = ta.subject_id
           JOIN public.academic_years ay
             ON ay.school_id = ta.school_id AND ay.id = ta.academic_year_id
          WHERE ta.school_id = $1
            AND ($2 = 'school_admin' OR ta.staff_user_id = $3)
          ORDER BY ay.start_date DESC, sc.name, sub.name, ta.id`,
        [schoolId, role, userId],
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const academicRecordArchiveMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/academic-records\/(academic-years|terms|classes|subjects)\/([^/]+)$/);
  if (method === "PATCH" && academicRecordArchiveMatch) {
    const schoolId = academicRecordArchiveMatch[1]!;
    const recordType = academicRecordArchiveMatch[2]! as "academic-years" | "terms" | "classes" | "subjects";
    const recordId = academicRecordArchiveMatch[3]!;
    if (!isUuid(schoolId) || !isUuid(recordId)) {
      throw new ApiError(400, "INVALID_ACADEMIC_RECORD_ID", "The school or academic record ID is invalid.");
    }
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody) ||
        typeof (requestBody as Record<string, unknown>).archived !== "boolean") {
      throw new ApiError(400, "INVALID_ARCHIVE_STATE", "Provide archived as true or false.");
    }
    const archived = (requestBody as Record<string, unknown>).archived as boolean;
    const config = {
      "academic-years": { table: "academic_years", column: "archived_at", value: archived ? "now()" : "NULL", activeOnly: false },
      "terms": { table: "terms", column: "archived_at", value: archived ? "now()" : "NULL", activeOnly: false },
      "classes": { table: "school_classes", column: "is_active", value: archived ? "false" : "true", activeOnly: true },
      "subjects": { table: "subjects", column: "is_active", value: archived ? "false" : "true", activeOnly: true },
    } as const;
    const selected = config[recordType];
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "ACADEMIC_RECORD_ARCHIVE_DENIED", "Only school administrators can archive or reactivate academic records.");
      }
      if (archived && recordType === "academic-years") {
        // Serialize year archival with term/class reactivation. The child
        // reactivation path locks this same parent row before checking it.
        await db.query(
          "SELECT id FROM public.academic_years WHERE school_id = $1 AND id = $2 FOR UPDATE",
          [schoolId, recordId],
        );
        const children = await db.query(
          `SELECT
             (SELECT count(*) FROM public.terms
               WHERE school_id = $1 AND academic_year_id = $2 AND archived_at IS NULL) +
             (SELECT count(*) FROM public.school_classes
               WHERE school_id = $1 AND academic_year_id = $2 AND is_active = true)
             AS active_children`,
          [schoolId, recordId],
        );
        if (Number(children.rows[0]?.active_children ?? 0) > 0) {
          throw new ApiError(409, "ACADEMIC_YEAR_HAS_ACTIVE_RECORDS", "Archive the year's active terms and classes first. No historical records will be deleted.");
        }
      }
      if (archived && recordType === "classes") {
        // Serialize class archival with admissions that lock the same class
        // and academic-year rows before creating the initial enrollment.
        await db.query(
          "SELECT id FROM public.school_classes WHERE school_id = $1 AND id = $2 FOR UPDATE",
          [schoolId, recordId],
        );
        const activeStudents = await db.query(
          "SELECT 1 FROM public.students WHERE school_id = $1 AND class_id = $2 AND student_status = 'active' LIMIT 1",
          [schoolId, recordId],
        );
        if (activeStudents.rows.length > 0) {
          throw new ApiError(409, "CLASS_HAS_ACTIVE_STUDENTS", "Move active students to another class before archiving this class.");
        }
        const assignments = await db.query(
          "SELECT 1 FROM public.teaching_assignments WHERE school_id = $1 AND class_id = $2 AND assignment_status = 'active' LIMIT 1",
          [schoolId, recordId],
        );
        if (assignments.rows.length > 0) {
          throw new ApiError(409, "CLASS_HAS_ACTIVE_ASSIGNMENTS", "Archive or reassign this class's active teacher assignments first.");
        }
      }
      if (!archived && recordType === "terms") {
        const parentYear = await db.query(
          `SELECT ay.archived_at IS NULL AS academic_year_active
             FROM public.terms t
             JOIN public.academic_years ay
               ON ay.school_id = t.school_id AND ay.id = t.academic_year_id
            WHERE t.school_id = $1 AND t.id = $2
            FOR UPDATE OF ay`,
          [schoolId, recordId],
        );
        if (parentYear.rows[0] && parentYear.rows[0].academic_year_active !== true) {
          throw new ApiError(409, "PARENT_ACADEMIC_YEAR_ARCHIVED", "Reactivate the academic year before reactivating one of its terms.");
        }
      }
      if (!archived && recordType === "classes") {
        const parentYear = await db.query(
          `SELECT ay.archived_at IS NULL AS academic_year_active
             FROM public.school_classes sc
             JOIN public.academic_years ay
               ON ay.school_id = sc.school_id AND ay.id = sc.academic_year_id
            WHERE sc.school_id = $1 AND sc.id = $2
            FOR UPDATE OF ay`,
          [schoolId, recordId],
        );
        if (parentYear.rows[0] && parentYear.rows[0].academic_year_active !== true) {
          throw new ApiError(409, "PARENT_ACADEMIC_YEAR_ARCHIVED", "Reactivate the academic year before reactivating one of its classes.");
        }
      }
      if (archived && recordType === "subjects") {
        const assignments = await db.query(
          "SELECT 1 FROM public.teaching_assignments WHERE school_id = $1 AND subject_id = $2 AND assignment_status = 'active' LIMIT 1",
          [schoolId, recordId],
        );
        if (assignments.rows.length > 0) {
          throw new ApiError(409, "SUBJECT_HAS_ACTIVE_ASSIGNMENTS", "Archive or reassign this subject's active teacher assignments first.");
        }
      }
      const updated = await db.query(
        `UPDATE public.${selected.table}
            SET ${selected.column} = ${selected.value}
          WHERE school_id = $1 AND id = $2
          RETURNING id::text AS id`,
        [schoolId, recordId],
      );
      if (!updated.rows[0]) {
        throw new ApiError(404, "ACADEMIC_RECORD_NOT_FOUND", "The academic record was not found in this school.");
      }
      await db.query(
        `INSERT INTO public.audit_events
           (school_id, actor_user_id, action, entity_type, entity_id, details)
         VALUES ($1, $2, $3, $4, $5, $6::jsonb)`,
        [schoolId, userId, archived ? "academic_record_archived" : "academic_record_reactivated",
          recordType, recordId, JSON.stringify({ archived })],
      );
      return { id: recordId, type: recordType, archived };
    });
    return { status: 200, body };
  }

  const academicYearsPostMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/academic-years$/);
  if (method === "POST" && academicYearsPostMatch) {
    const schoolId = academicYearsPostMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) throw new ApiError(400, "INVALID_ACADEMIC_YEAR", "Provide an academic year object.");
    const input = requestBody as Record<string, unknown>;
    const name = typeof input.name === "string" ? input.name.trim() : "";
    const startDate = typeof input.startDate === "string" ? input.startDate : "";
    const endDate = typeof input.endDate === "string" ? input.endDate : "";
    const status = input.status === undefined ? "planned" : input.status;
    if (!name || name.length > 100 || !isDateOnly(startDate) || !isDateOnly(endDate) || endDate < startDate || !["planned", "active", "completed"].includes(String(status))) {
      throw new ApiError(400, "INVALID_ACADEMIC_YEAR", "Provide a name, valid start and end dates, and a valid status.");
    }
    const result = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "ACADEMIC_YEAR_CREATE_DENIED", "Only school administrators can create academic years.");
      try {
        const inserted = await db.query(
          `INSERT INTO public.academic_years (school_id, name, start_date, end_date, status)
           VALUES ($1, $2, $3, $4, $5)
           RETURNING id::text AS id, school_id::text AS "schoolId", name,
                     start_date::text AS "startDate", end_date::text AS "endDate", status`,
          [schoolId, name, startDate, endDate, status],
        );
        return inserted.rows[0] ?? {};
      } catch (error) {
        if (isDatabaseConstraintError(error)) throw new ApiError(409, "ACADEMIC_YEAR_CONFLICT", "An academic year with that name already exists or the dates are invalid.");
        throw error;
      }
    });
    return { status: 201, body: result as Record<string, unknown> };
  }

  const termsPostMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/terms$/);
  if (method === "POST" && termsPostMatch) {
    const schoolId = termsPostMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) throw new ApiError(400, "INVALID_TERM", "Provide a term object.");
    const input = requestBody as Record<string, unknown>;
    const academicYearId = input.academicYearId;
    const name = typeof input.name === "string" ? input.name.trim() : "";
    const startDate = typeof input.startDate === "string" ? input.startDate : "";
    const endDate = typeof input.endDate === "string" ? input.endDate : "";
    if (typeof academicYearId !== "string" || !isUuid(academicYearId) || !name || name.length > 100 || !isDateOnly(startDate) || !isDateOnly(endDate) || endDate < startDate) {
      throw new ApiError(400, "INVALID_TERM", "Provide a valid academicYearId, name and date range.");
    }
    const result = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "TERM_CREATE_DENIED", "Only school administrators can create terms.");
      try {
        const inserted = await db.query(
          `INSERT INTO public.terms (school_id, academic_year_id, name, start_date, end_date)
           SELECT $1, ay.id, $3, $4::date, $5::date
             FROM public.academic_years ay
            WHERE ay.school_id = $1 AND ay.id = $2
              AND ay.archived_at IS NULL
              AND $4::date >= ay.start_date AND $5::date <= ay.end_date
           FOR UPDATE
           RETURNING id::text AS id, school_id::text AS "schoolId",
                     academic_year_id::text AS "academicYearId", name,
                     start_date::text AS "startDate", end_date::text AS "endDate"`,
          [schoolId, academicYearId, name, startDate, endDate],
        );
        if (!inserted.rows[0]) throw new ApiError(409, "TERM_OUTSIDE_ACADEMIC_YEAR", "Choose an active academic year and keep the term dates within that year.");
        return inserted.rows[0];
      } catch (error) {
        if (isDatabaseConstraintError(error)) throw new ApiError(409, "TERM_CONFLICT", "A term with that name already exists in this academic year or its references are invalid.");
        throw error;
      }
    });
    return { status: 201, body: result as Record<string, unknown> };
  }

  const classesPostMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/classes$/);
  if (method === "POST" && classesPostMatch) {
    const schoolId = classesPostMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) throw new ApiError(400, "INVALID_CLASS", "Provide a class object.");
    const input = requestBody as Record<string, unknown>;
    const academicYearId = input.academicYearId;
    const name = typeof input.name === "string" ? input.name.trim() : "";
    const streamName = input.streamName === undefined ? "" : (typeof input.streamName === "string" ? input.streamName.trim() : null);
    if (typeof academicYearId !== "string" || !isUuid(academicYearId) || !name || name.length > 100 || streamName === null || streamName.length > 100) {
      throw new ApiError(400, "INVALID_CLASS", "Provide a valid academicYearId, class name and optional stream name.");
    }
    const result = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "CLASS_CREATE_DENIED", "Only school administrators can create classes.");
      try {
        const inserted = await db.query(
          `INSERT INTO public.school_classes (school_id, academic_year_id, name, stream_name)
           SELECT $1, ay.id, $3, $4
             FROM public.academic_years ay
            WHERE ay.school_id = $1 AND ay.id = $2 AND ay.archived_at IS NULL
           FOR UPDATE
           RETURNING id::text AS id, school_id::text AS "schoolId",
                     academic_year_id::text AS "academicYearId", name,
                     stream_name AS "streamName", is_active AS "isActive"`,
          [schoolId, academicYearId, name, streamName],
        );
        if (!inserted.rows[0]) {
          throw new ApiError(409, "ACADEMIC_YEAR_NOT_ACTIVE", "Choose an existing, active academic year before creating a class.");
        }
        return inserted.rows[0];
      } catch (error) {
        if (isDatabaseConstraintError(error)) throw new ApiError(409, "CLASS_CONFLICT", "The class already exists for this academic year or the academic year is invalid.");
        throw error;
      }
    });
    return { status: 201, body: result as Record<string, unknown> };
  }

  const subjectsPostMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/subjects$/);
  if (method === "POST" && subjectsPostMatch) {
    const schoolId = subjectsPostMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) throw new ApiError(400, "INVALID_SUBJECT", "Provide a subject object.");
    const input = requestBody as Record<string, unknown>;
    const name = typeof input.name === "string" ? input.name.trim() : "";
    const code = typeof input.code === "string" ? input.code.trim().toUpperCase() : "";
    if (!name || name.length > 100 || !code || code.length > 30 || !/^[A-Z0-9_-]+$/.test(code)) {
      throw new ApiError(400, "INVALID_SUBJECT", "Provide a subject name and a code containing only letters, numbers, hyphens or underscores.");
    }
    const result = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") throw new ApiError(403, "SUBJECT_CREATE_DENIED", "Only school administrators can create subjects.");
      try {
        const inserted = await db.query(
          `INSERT INTO public.subjects (school_id, name, code)
           VALUES ($1, $2, $3)
           RETURNING id::text AS id, school_id::text AS "schoolId",
                     name, code, is_active AS "isActive"`,
          [schoolId, name, code],
        );
        return inserted.rows[0] ?? {};
      } catch (error) {
        if (isDatabaseConstraintError(error)) throw new ApiError(409, "SUBJECT_CONFLICT", "A subject with that code already exists in this school.");
        throw error;
      }
    });
    return { status: 201, body: result as Record<string, unknown> };
  }

  const academicYearsMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/academic-years$/);
  if (method === "GET" && academicYearsMatch) {
    const schoolId = academicYearsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      const includeArchived = url.searchParams.get("includeArchived") === "true";
      if (includeArchived && role !== "school_admin") {
        throw new ApiError(403, "ARCHIVED_YEAR_LIST_DENIED", "Only school administrators can view archived academic years.");
      }
      const result = await db.query(
        `SELECT id::text AS id, school_id::text AS "schoolId",
                name, start_date::text AS "startDate",
                end_date::text AS "endDate", status,
                archived_at AS "archivedAt"
           FROM public.academic_years
          WHERE school_id = $1 AND (archived_at IS NULL OR $2::boolean)
          ORDER BY start_date DESC, id`,
        [schoolId, includeArchived],
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const termsMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/terms$/);
  if (method === "GET" && termsMatch) {
    const schoolId = termsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const academicYearId = url.searchParams.get("academicYearId");
    if (academicYearId && !isUuid(academicYearId)) {
      throw new ApiError(400, "INVALID_ACADEMIC_YEAR_ID", "The academic year ID is invalid.");
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      const includeArchived = url.searchParams.get("includeArchived") === "true";
      if (includeArchived && role !== "school_admin") {
        throw new ApiError(403, "ARCHIVED_TERM_LIST_DENIED", "Only school administrators can view archived terms.");
      }
      const values: unknown[] = [schoolId, includeArchived];
      const yearFilter = academicYearId ? " AND academic_year_id = $3" : "";
      if (academicYearId) values.push(academicYearId);
      const result = await db.query(
        `SELECT id::text AS id, school_id::text AS "schoolId",
                academic_year_id::text AS "academicYearId",
                name, start_date::text AS "startDate",
                end_date::text AS "endDate", is_active AS "isActive",
                archived_at AS "archivedAt"
           FROM public.terms
          WHERE school_id = $1 AND (archived_at IS NULL OR $2::boolean)${yearFilter}
          ORDER BY start_date, id`,
        values,
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const subjectsMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/subjects$/);
  if (method === "GET" && subjectsMatch) {
    const schoolId = subjectsMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && role !== "teacher") {
        throw new ApiError(403, "SUBJECT_LIST_ACCESS_DENIED", "Only school administrators and teachers can load the subject list.");
      }
      const includeArchived = url.searchParams.get("includeArchived") === "true";
      if (includeArchived && role !== "school_admin") {
        throw new ApiError(403, "ARCHIVED_SUBJECT_LIST_DENIED", "Only school administrators can view archived subjects.");
      }
      const result = await db.query(
        `SELECT id::text AS id, school_id::text AS "schoolId",
                name, code, is_active AS "isActive"
           FROM public.subjects
          WHERE school_id = $1 AND (is_active = true OR ($2 = 'school_admin' AND $3::boolean))
          ORDER BY name, code, id`,
        [schoolId, role, includeArchived],
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const classMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/classes$/);
  if (method === "GET" && classMatch) {
    const schoolId = classMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && role !== "teacher") {
        throw new ApiError(403, "CLASS_LIST_ACCESS_DENIED", "Only school administrators and teachers can load the class roster.");
      }
      const includeArchived = url.searchParams.get("includeArchived") === "true";
      if (includeArchived && role !== "school_admin") {
        throw new ApiError(403, "ARCHIVED_CLASS_LIST_DENIED", "Only school administrators can view archived classes.");
      }
      const result = await db.query(
        `SELECT id::text AS id, school_id::text AS "schoolId",
                name, stream_name AS "streamName", is_active AS "isActive"
           FROM public.school_classes
          WHERE school_id = $1 AND (is_active = true OR ($2 = 'school_admin' AND $3::boolean))
          ORDER BY name, stream_name, id`,
        [schoolId, role, includeArchived],
      );
      return { items: result.rows };
    });
    return { status: 200, body };
  }

  const studentPostMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/students$/);
  if (method === "POST" && studentPostMatch) {
    const schoolId = studentPostMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    if (typeof requestBody !== "object" || requestBody === null || Array.isArray(requestBody)) {
      throw new ApiError(400, "INVALID_STUDENT", "Provide a student admission object.");
    }
    const input = requestBody as Record<string, unknown>;
    const admissionNumber = typeof input.admissionNumber === "string" ? input.admissionNumber.trim() : "";
    const displayName = typeof input.displayName === "string" ? input.displayName.trim() : "";
    const classId = input.classId === undefined || input.classId === null || input.classId === "" ? null : input.classId;
    const operationId = input.operationId === undefined ? null : input.operationId;
    if (!admissionNumber || admissionNumber.length > 40
        || !displayName || displayName.length > 160
        || (classId !== null && (typeof classId !== "string" || !isUuid(classId)))) {
      throw new ApiError(400, "INVALID_STUDENT", "Admission number must be 1–40 characters, learner name 1–160 characters, and classId must be a valid class ID or omitted.");
    }
    if (operationId !== null && (typeof operationId !== "string" || !isUuid(operationId))) {
      throw new ApiError(400, "INVALID_OPERATION_ID", "The admission operation ID is invalid.");
    }
    const payloadHash = operationId === null ? null : createHash("sha256")
      .update(JSON.stringify({ admissionNumber, displayName, classId }))
      .digest("hex");
    let replayed = false;
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin") {
        throw new ApiError(403, "STUDENT_ADMISSION_DENIED", "Only school administrators can register students.");
      }
      if (operationId !== null && payloadHash !== null) {
        await db.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [operationId]);
        const previous = await db.query(
          `SELECT school_id::text AS "schoolId", actor_user_id::text AS "actorUserId",
                  operation_type AS "operationType", payload_sha256 AS "payloadHash",
                  outcome_status AS "outcomeStatus", outcome_json AS outcome
             FROM public.sync_operation_receipts
            WHERE operation_id = $1`,
          [operationId],
        );
        if (previous.rows[0]) {
          const receipt = previous.rows[0];
          if (receipt.schoolId !== schoolId || receipt.actorUserId !== userId
              || receipt.operationType !== "student.admission"
              || receipt.payloadHash !== payloadHash
              || receipt.outcomeStatus !== "accepted") {
            throw new ApiError(409, "STUDENT_ADMISSION_OPERATION_CONFLICT", "This saved admission could not be matched to its original submission. Keep the draft for school review.");
          }
          const outcome = receipt.outcome;
          const savedStudent = typeof outcome === "object" && outcome !== null && !Array.isArray(outcome)
            ? (outcome as Record<string, unknown>).student
            : undefined;
          if (typeof savedStudent !== "object" || savedStudent === null || Array.isArray(savedStudent)) {
            throw new Error("The saved student admission receipt is incomplete.");
          }
          replayed = true;
          return savedStudent as Record<string, unknown>;
        }
      }
      if (classId !== null) {
        const activeClass = await db.query(
          `SELECT sc.id
             FROM public.school_classes sc
             JOIN public.academic_years ay
               ON ay.school_id = sc.school_id AND ay.id = sc.academic_year_id
            WHERE sc.school_id = $1 AND sc.id = $2
              AND sc.is_active = true AND ay.archived_at IS NULL
            LIMIT 1
            FOR UPDATE OF sc, ay`,
          [schoolId, classId],
        );
        if (!activeClass.rows[0]) {
          throw new ApiError(409, "STUDENT_CLASS_NOT_ACTIVE", "Choose an active class in an active academic year, or leave the class unassigned.");
        }
      }
      try {
        const inserted = await db.query(
          `INSERT INTO public.students (school_id, admission_number, display_name, class_id)
           VALUES ($1, $2, $3, $4)
           RETURNING id::text AS id, school_id::text AS "schoolId",
                     admission_number AS "admissionNumber", display_name AS "displayName",
                     class_id::text AS "classId", student_status AS "studentStatus"`,
          [schoolId, admissionNumber, displayName, classId],
        );
        if (!inserted.rows[0]) throw new Error("Student admission did not return a record.");
        if (classId !== null) {
          const enrollment = await db.query(
            `INSERT INTO public.student_class_enrollments
               (school_id, student_id, class_id, start_date)
             VALUES ($1, $2, $3, CURRENT_DATE)
             RETURNING id::text AS id`,
            [schoolId, inserted.rows[0].id, classId],
          );
          if (!enrollment.rows[0]) {
            throw new Error("Student class enrollment did not return a record.");
          }
        }
        await db.query(
          `INSERT INTO public.audit_events
             (school_id, actor_user_id, action, entity_type, entity_id, details)
           VALUES ($1, $2, 'student_admitted', 'student', $3, $4::jsonb)`,
          [schoolId, userId, inserted.rows[0].id, JSON.stringify({ classAssigned: classId !== null })],
        );
        if (operationId !== null && payloadHash !== null) {
          await db.query(
            `INSERT INTO public.sync_operation_receipts(
               operation_id, school_id, actor_user_id, operation_type,
               payload_sha256, outcome_status, outcome_json
             ) VALUES ($1,$2,$3,'student.admission',$4,'accepted',$5::jsonb)`,
            [operationId, schoolId, userId, payloadHash, JSON.stringify({ student: inserted.rows[0] })],
          );
        }
        return inserted.rows[0];
      } catch (error) {
        if (isDatabaseConstraintError(error)) {
          throw new ApiError(409, "STUDENT_ADMISSION_CONFLICT", "The admission number is already used or the selected class is not available in this school.");
        }
        throw error;
      }
    });
    return { status: replayed ? 200 : 201, body: body as Record<string, unknown> };
  }

  const studentMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/students$/);
  if (method === "GET" && studentMatch) {
    const schoolId = studentMatch[1]!;
    if (!isUuid(schoolId)) throw new ApiError(400, "INVALID_SCHOOL_ID", "The school ID is invalid.");
    const classId = url.searchParams.get("classId");
    const cursor = url.searchParams.get("cursor");
    if (classId && !isUuid(classId)) throw new ApiError(400, "INVALID_CLASS_ID", "The class ID is invalid.");
    if (cursor && !isUuid(cursor)) throw new ApiError(400, "INVALID_CURSOR", "The page cursor is invalid.");
    const requestedLimit = Number(url.searchParams.get("limit") ?? "50");
    if (!Number.isInteger(requestedLimit) || requestedLimit < 1 || requestedLimit > 100) {
      throw new ApiError(400, "INVALID_LIMIT", "The page limit must be between 1 and 100.");
    }

    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (role !== "school_admin" && role !== "teacher") {
        throw new ApiError(403, "STUDENT_LIST_ACCESS_DENIED", "Only school administrators and teachers can load the student roster.");
      }
      const values: unknown[] = [schoolId];
      const filters = ["school_id = $1"];
      if (classId) {
        values.push(classId);
        filters.push(`class_id = $${values.length}`);
      }
      if (cursor) {
        values.push(cursor);
        filters.push(`id > $${values.length}::uuid`);
      }
      values.push(requestedLimit + 1);
      const result = await db.query(
        `SELECT id::text AS id, school_id::text AS "schoolId",
                admission_number AS "admissionNumber",
                display_name AS "displayName",
                class_id::text AS "classId",
                student_status AS "studentStatus"
           FROM public.students
          WHERE ${filters.join(" AND ")}
          ORDER BY id
          LIMIT $${values.length}`,
        values,
      );
      const hasMore = result.rows.length > requestedLimit;
      const items = result.rows.slice(0, requestedLimit);
      return {
        items,
        nextCursor: hasMore ? String(items[items.length - 1]?.id) : null,
      };
    });
    return { status: 200, body };
  }


  const timetableMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/timetable(?:\/([^/]+))?$/);
  if (timetableMatch) {
    const schoolId = timetableMatch[1]!;
    const entryId = timetableMatch[2];
    if (!isUuid(schoolId) || (entryId && !isUuid(entryId))) {
      throw new ApiError(400, "INVALID_TIMETABLE_ID", "The school or timetable ID is invalid.");
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (method === "GET") {
        if (role !== "school_admin" && role !== "teacher") {
          throw new ApiError(403, "TIMETABLE_ACCESS_DENIED", "Only school administrators and teachers can view staff timetable records.");
        }
        const result = await db.query(
          `SELECT e.id::text AS id, e.school_id::text AS "schoolId",
                  e.academic_year_id::text AS "academicYearId",
                  e.class_id::text AS "classId", c.name AS "className",
                  e.subject_id::text AS "subjectId", s.name AS "subjectName",
                  e.teacher_user_id::text AS "teacherUserId",
                  ua.display_name AS "teacherName",
                  e.weekday AS weekday, to_char(e.starts_at, 'HH24:MI') AS "startsAt",
                  to_char(e.ends_at, 'HH24:MI') AS "endsAt", e.room AS room
             FROM public.school_timetable_entries e
             JOIN public.school_classes c ON c.school_id=e.school_id AND c.id=e.class_id
             JOIN public.subjects s ON s.school_id=e.school_id AND s.id=e.subject_id
             LEFT JOIN public.user_accounts ua ON ua.id=e.teacher_user_id
            WHERE e.school_id=$1 AND ($2::uuid IS NULL OR e.class_id=$2)
            ORDER BY e.weekday, e.starts_at, c.name`,
          [schoolId, url.searchParams.get("classId")],
        );
        return { items: result.rows };
      }
      if (role !== "school_admin") {
        throw new ApiError(403, "TIMETABLE_MANAGE_DENIED", "Only school administrators can change the timetable.");
      }
      if (method === "POST") {
        const input = typeof requestBody === "object" && requestBody !== null && !Array.isArray(requestBody)
          ? requestBody as Record<string, unknown> : {};
        const academicYearId = typeof input.academicYearId === "string" ? input.academicYearId : "";
        const classId = typeof input.classId === "string" ? input.classId : "";
        const subjectId = typeof input.subjectId === "string" ? input.subjectId : "";
        const teacherUserId = input.teacherUserId === null || input.teacherUserId === undefined || input.teacherUserId === "" ? null : input.teacherUserId;
        const weekday = input.weekday;
        const startsAt = typeof input.startsAt === "string" ? input.startsAt : "";
        const endsAt = typeof input.endsAt === "string" ? input.endsAt : "";
        const room = typeof input.room === "string" ? input.room.trim() : "";
        if (![academicYearId, classId, subjectId].every(isUuid) ||
            !Number.isInteger(weekday) || Number(weekday) < 1 || Number(weekday) > 7 ||
            !/^([01]\d|2[0-3]):[0-5]\d$/.test(startsAt) ||
            !/^([01]\d|2[0-3]):[0-5]\d$/.test(endsAt) || endsAt <= startsAt ||
            room.length > 80 || (teacherUserId !== null && (typeof teacherUserId !== "string" || !isUuid(teacherUserId)))) {
          throw new ApiError(400, "INVALID_TIMETABLE_ENTRY", "Check the class, subject, day, teacher and lesson times.");
        }
        const result = await db.query(
          `INSERT INTO public.school_timetable_entries
             (school_id, academic_year_id, class_id, subject_id, teacher_user_id,
              weekday, starts_at, ends_at, room, created_by)
           SELECT $1, ay.id, c.id, s.id, $5, $6, $7::time, $8::time, $9, $10
             FROM public.academic_years ay
             JOIN public.school_classes c ON c.school_id=ay.school_id AND c.academic_year_id=ay.id
             JOIN public.subjects s ON s.school_id=ay.school_id AND s.id=$4 AND s.is_active=true
            WHERE ay.school_id=$1 AND ay.id=$2 AND ay.archived_at IS NULL
              AND c.id=$3 AND c.is_active=true
              AND ($5::uuid IS NULL OR EXISTS (
                SELECT 1 FROM public.school_memberships sm
                 WHERE sm.school_id=$1 AND sm.user_id=$5 AND sm.role='teacher' AND sm.status='active'
              ))
           RETURNING id::text AS id, school_id::text AS "schoolId",
             academic_year_id::text AS "academicYearId", class_id::text AS "classId",
             subject_id::text AS "subjectId", teacher_user_id::text AS "teacherUserId",
             weekday, to_char(starts_at,'HH24:MI') AS "startsAt",
             to_char(ends_at,'HH24:MI') AS "endsAt", room`,
          [schoolId, academicYearId, classId, subjectId, teacherUserId, weekday, startsAt, endsAt, room, userId],
        );
        if (!result.rows[0]) throw new ApiError(409, "TIMETABLE_REFERENCE_INVALID", "Choose an active class, subject and academic year from this school. The teacher must be an active teacher.");
        await db.query(
          `INSERT INTO public.audit_events (school_id, actor_user_id, action, entity_type, entity_id)
           VALUES ($1,$2,'timetable_entry_created','timetable_entry',$3)`,
          [schoolId, userId, result.rows[0].id],
        );
        return result.rows[0];
      }
      if (method === "PATCH" && entryId) {
        const input = typeof requestBody === "object" && requestBody !== null && !Array.isArray(requestBody)
          ? requestBody as Record<string, unknown> : {};
        const startsAt = typeof input.startsAt === "string" ? input.startsAt : "";
        const endsAt = typeof input.endsAt === "string" ? input.endsAt : "";
        const weekday = input.weekday;
        const room = typeof input.room === "string" ? input.room.trim() : "";
        if (!Number.isInteger(weekday) || Number(weekday) < 1 || Number(weekday) > 7 ||
            !/^([01]\d|2[0-3]):[0-5]\d$/.test(startsAt) ||
            !/^([01]\d|2[0-3]):[0-5]\d$/.test(endsAt) || endsAt <= startsAt || room.length > 80) {
          throw new ApiError(400, "INVALID_TIMETABLE_ENTRY", "Check the day, lesson times and room.");
        }
        const result = await db.query(
          `UPDATE public.school_timetable_entries
              SET weekday=$3, starts_at=$4::time, ends_at=$5::time, room=$6, updated_at=now()
            WHERE school_id=$1 AND id=$2
            RETURNING id::text AS id, weekday, to_char(starts_at,'HH24:MI') AS "startsAt",
                      to_char(ends_at,'HH24:MI') AS "endsAt", room`,
          [schoolId, entryId, weekday, startsAt, endsAt, room],
        );
        if (!result.rows[0]) throw new ApiError(404, "TIMETABLE_ENTRY_NOT_FOUND", "The timetable entry was not found.");
        return result.rows[0];
      }
    });
    return { status: method === "POST" ? 201 : 200, body: body as Record<string, unknown> };
  }

  const calendarMatch = url.pathname.match(/^\/v1\/schools\/([^/]+)\/calendar-events(?:\/([^/]+))?$/);
  if (calendarMatch) {
    const schoolId = calendarMatch[1]!;
    const eventId = calendarMatch[2];
    if (!isUuid(schoolId) || (eventId && !isUuid(eventId))) {
      throw new ApiError(400, "INVALID_CALENDAR_ID", "The school or event ID is invalid.");
    }
    const body = await database.withUser(identitySubject, async (db, userId) => {
      const role = await assertSchoolMembership(db, userId, schoolId);
      if (method === "GET") {
        const audience = role === "guardian" ? "parents" : role === "student" ? "students" : role === "teacher" || role === "staff" ? "staff" : "all";
        const result = await db.query(
          `SELECT id::text AS id, school_id::text AS "schoolId", title, description,
                  event_date::text AS "eventDate", end_date::text AS "endDate",
                  audience, status
             FROM public.school_calendar_events
            WHERE school_id=$1 AND status='published'
              AND (audience='all' OR audience=$2)
            ORDER BY event_date, title`,
          [schoolId, audience],
        );
        return { items: result.rows };
      }
      if (role !== "school_admin") {
        throw new ApiError(403, "CALENDAR_MANAGE_DENIED", "Only school administrators can change school calendar events.");
      }
      if (method === "POST") {
        const input = typeof requestBody === "object" && requestBody !== null && !Array.isArray(requestBody)
          ? requestBody as Record<string, unknown> : {};
        const title = typeof input.title === "string" ? input.title.trim() : "";
        const description = typeof input.description === "string" ? input.description.trim() : "";
        const eventDate = typeof input.eventDate === "string" ? input.eventDate : "";
        const endDate = input.endDate === null || input.endDate === undefined || input.endDate === "" ? null : input.endDate;
        const audience = input.audience ?? "all";
        const status = input.status ?? "published";
        if (title.length < 2 || title.length > 160 || description.length > 4000 ||
            !isDateOnly(eventDate) || (endDate !== null && (typeof endDate !== "string" || !isDateOnly(endDate) || endDate < eventDate)) ||
            !["all","students","parents","staff"].includes(String(audience)) ||
            !["draft","published","cancelled"].includes(String(status))) {
          throw new ApiError(400, "INVALID_CALENDAR_EVENT", "Check the event title, dates, audience and status.");
        }
        const result = await db.query(
          `INSERT INTO public.school_calendar_events
             (school_id,title,description,event_date,end_date,audience,status,created_by)
           VALUES ($1,$2,$3,$4::date,$5::date,$6,$7,$8)
           RETURNING id::text AS id, school_id::text AS "schoolId", title, description,
             event_date::text AS "eventDate", end_date::text AS "endDate", audience, status`,
          [schoolId,title,description,eventDate,endDate,audience,status,userId],
        );
        if (!result.rows[0]) throw new Error("Calendar event insert did not return a record.");
        await db.query(
          `INSERT INTO public.audit_events (school_id,actor_user_id,action,entity_type,entity_id)
           VALUES ($1,$2,'calendar_event_created','calendar_event',$3)`,
          [schoolId,userId,result.rows[0].id],
        );
        return result.rows[0];
      }
      if (method === "PATCH" && eventId) {
        const input = typeof requestBody === "object" && requestBody !== null && !Array.isArray(requestBody)
          ? requestBody as Record<string, unknown> : {};
        const status = input.status;
        if (!["draft","published","cancelled"].includes(String(status))) {
          throw new ApiError(400, "INVALID_CALENDAR_EVENT_STATUS", "Choose draft, published or cancelled.");
        }
        const result = await db.query(
          `UPDATE public.school_calendar_events SET status=$3, updated_at=now()
            WHERE school_id=$1 AND id=$2
            RETURNING id::text AS id, title, status`,
          [schoolId,eventId,status],
        );
        if (!result.rows[0]) throw new ApiError(404, "CALENDAR_EVENT_NOT_FOUND", "The calendar event was not found.");
        return result.rows[0];
      }
    });
    return { status: method === "POST" ? 201 : 200, body: body as Record<string, unknown> };
  }

  throw new ApiError(404, "NOT_FOUND", "The requested endpoint does not exist.");
}


async function readJsonBody(request: IncomingMessage): Promise<unknown> {
  const contentType = request.headers["content-type"];
  if (typeof contentType !== "string" || !contentType.toLowerCase().includes("application/json")) {
    throw new ApiError(415, "JSON_REQUIRED", "Send the request body as JSON.");
  }
  const chunks: Buffer[] = [];
  let totalBytes = 0;
  for await (const chunk of request) {
    const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    totalBytes += buffer.length;
    if (totalBytes > 262144) {
      throw new ApiError(413, "BODY_TOO_LARGE", "The request body is too large.");
    }
    chunks.push(buffer);
  }
  try {
    return JSON.parse(Buffer.concat(chunks).toString("utf8")) as unknown;
  } catch {
    throw new ApiError(400, "INVALID_JSON", "The request body is not valid JSON.");
  }
}

export function createApiServer(dependencies: ApiDependencies & {
  rateLimitMaxRequests?: number;
  rateLimitWindowMs?: number;
  guardianLinkRequestRateLimitMaxRequests?: number;
  guardianLinkRequestRateLimitWindowMs?: number;
  adminActivationCodeRateLimitMaxRequests?: number;
  adminActivationCodeRateLimitWindowMs?: number;
}): Server {
  requireAdminActivationPepper(dependencies.adminActivationPepper);
  const rateLimiter = new AuthenticatedRequestRateLimiter(
    dependencies.rateLimitMaxRequests ?? 600,
    dependencies.rateLimitWindowMs ?? 60_000,
  );
  // A smaller per-account limit protects the school review queue from spam.
  const guardianLinkRequestRateLimiter = new AuthenticatedRequestRateLimiter(
    dependencies.guardianLinkRequestRateLimitMaxRequests ?? 10,
    dependencies.guardianLinkRequestRateLimitWindowMs ?? 60_000,
  );
  const adminActivationCodeRateLimiter = new AuthenticatedRequestRateLimiter(
    dependencies.adminActivationCodeRateLimitMaxRequests ?? 5,
    dependencies.adminActivationCodeRateLimitWindowMs ?? 15 * 60_000,
  );
  const memberInvitationRateLimiter = new AuthenticatedRequestRateLimiter(8, 15 * 60_000);
  return createServer((request, response) => {
    void handleRequest(
      request,
      response,
      dependencies,
      rateLimiter,
      guardianLinkRequestRateLimiter,
      adminActivationCodeRateLimiter,
      memberInvitationRateLimiter,
    );
  });
}

async function handleRequest(
  request: IncomingMessage,
  response: ServerResponse,
  dependencies: ApiDependencies,
  rateLimiter: AuthenticatedRequestRateLimiter,
  guardianLinkRequestRateLimiter: AuthenticatedRequestRateLimiter,
  adminActivationCodeRateLimiter: AuthenticatedRequestRateLimiter,
  memberInvitationRateLimiter: AuthenticatedRequestRateLimiter,
): Promise<void> {
  const requestId = randomUUID();
  try {
    const url = new URL(request.url ?? "/", "http://localhost");
    if (request.method === "GET" && url.pathname === "/health") {
      send(response, 200, { status: "ok" }, requestId);
      return;
    }
    if (request.method === "GET" && url.pathname === "/ready") {
      const ready = await (dependencies.readiness?.() ?? Promise.resolve(true));
      send(response, ready ? 200 : 503, { status: ready ? "ready" : "not_ready" }, requestId);
      return;
    }
    const identitySubject = await dependencies.authenticator.authenticate(request.headers);
    const rateLimit = rateLimiter.consume(identitySubject);
    if (!rateLimit.allowed) {
      response.setHeader("retry-after", String(rateLimit.retryAfterSeconds));
      send(response, 429, {
        code: "RATE_LIMITED",
        message: "Too many requests. Wait briefly and try again.",
      }, requestId);
      return;
    }
    if (request.method === "POST" && url.pathname === "/v1/admin/activation/redeem") {
      const activationLimit = adminActivationCodeRateLimiter.consume(identitySubject);
      if (!activationLimit.allowed) {
        response.setHeader("retry-after", String(activationLimit.retryAfterSeconds));
        send(response, 429, {
          code: "ADMIN_ACTIVATION_RATE_LIMITED",
          message: "Too many activation attempts. Wait before trying again.",
        }, requestId);
        return;
      }
    }
    if (
      (request.method === "POST" && (
        url.pathname === "/v1/member-invitations/redeem" ||
        /^\/v1\/schools\/[^/]+\/member-invitations$/.test(url.pathname)
      )) ||
      (request.method === "PATCH" && /^\/v1\/schools\/[^/]+\/member-invitations\/[^/]+$/.test(url.pathname))
    ) {
      const invitationLimit = memberInvitationRateLimiter.consume(identitySubject);
      if (!invitationLimit.allowed) {
        response.setHeader("retry-after", String(invitationLimit.retryAfterSeconds));
        send(response, 429, {
          code: "MEMBER_INVITATION_RATE_LIMITED",
          message: "Too many invitation attempts. Wait before trying again.",
        }, requestId);
        return;
      }
    }
    if (request.method === "POST" &&
        /^\/v1\/schools\/[^/]+\/guardians\/link-requests$/.test(url.pathname)) {
      const guardianRequestLimit = guardianLinkRequestRateLimiter.consume(identitySubject);
      if (!guardianRequestLimit.allowed) {
        response.setHeader("retry-after", String(guardianRequestLimit.retryAfterSeconds));
        send(response, 429, {
          code: "GUARDIAN_LINK_REQUEST_RATE_LIMITED",
          message: "Too many child-link requests. Wait briefly before sending another.",
        }, requestId);
        return;
      }
    }
    const needsJsonBody = (request.method === "POST" || request.method === "PATCH") && (
      /^\/v1\/schools\/[^/]+\/attendance\/sync$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/fees\/payments\/sync$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/fees\/payments\/[^/]+\/reversals$/.test(url.pathname)
      || url.pathname === "/v1/admin/activation/redeem"
      || url.pathname === "/v1/member-invitations/redeem"
      || /^\/v1\/schools\/[^/]+\/member-invitations$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/member-invitations\/[^/]+$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/fees\/invoices$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/announcements$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/homework$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/timetable$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/timetable\/[^/]+$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/calendar-events$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/calendar-events\/[^/]+$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/results$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/results\/[^/]+$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/(academic-years|terms|classes|subjects)$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/academic-records\/(academic-years|terms|classes|subjects)\/[^/]+$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/teaching-assignments$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/teaching-assignments\/[^/]+$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/staff\/[^/]+\/employment-status$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/members\/[^/]+$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/guardians\/links$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/guardians\/links\/[^/]+$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/guardians\/link-requests$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/guardians\/link-requests\/[^/]+$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/contact-requests$/.test(url.pathname)
      || /^\/v1\/schools\/[^/]+\/contact-requests\/[^/]+$/.test(url.pathname)
      || (request.method === "POST" && /^\/v1\/schools\/[^/]+\/students$/.test(url.pathname))
    );
    const requestBody = needsJsonBody ? await readJsonBody(request) : undefined;
    const result = await route(request.method ?? "GET", url, identitySubject, dependencies.database, dependencies.adminActivationPepper, requestBody);
    send(response, result.status, result.body, requestId);
  } catch (error) {
    if (error instanceof FeeInvoiceInputError) {
      send(response, 400, { code: "INVALID_FEE_INVOICE", message: error.message }, requestId);
      return;
    }
    if (error instanceof FeePaymentInputError) {
      send(response, 400, { code: "INVALID_FEE_PAYMENT", message: error.message }, requestId);
      return;
    }
    if (error instanceof FeePaymentReversalInputError) {
      send(response, 400, { code: "INVALID_FEE_PAYMENT_REVERSAL", message: error.message }, requestId);
      return;
    }
    if (error instanceof FeeBalanceExceededError) {
      send(response, 409, { code: "FEE_BALANCE_EXCEEDED", message: error.message }, requestId);
      return;
    }
    if (error instanceof FeePaymentConflictError) {
      send(response, 409, { code: "FEE_PAYMENT_CONFLICT", message: error.message }, requestId);
      return;
    }
    if (error instanceof AttendanceInputError) {
      send(response, 400, { code: "INVALID_ATTENDANCE_REQUEST", message: error.message }, requestId);
      return;
    }
    if (error instanceof AuthenticationError) {
      send(response, 401, { code: "UNAUTHORIZED", message: error.message }, requestId);
      return;
    }
    if (error instanceof UnknownAccountError) {
      send(response, 403, { code: "ACCOUNT_NOT_REGISTERED", message: error.message }, requestId);
      return;
    }
    if (error instanceof ApiError) {
      send(response, error.status, { code: error.code, message: error.message }, requestId);
      return;
    }
    send(response, 500, {
      code: "INTERNAL_ERROR",
      message: "The request could not be completed. Provide the request ID to the school support team.",
    }, requestId);
  }
}
