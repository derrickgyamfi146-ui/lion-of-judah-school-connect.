import { createHash } from "node:crypto";
import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import type { Server } from "node:http";
import { AuthenticationError } from "./auth.js";
import type { Queryable, UserDatabase } from "./database.js";
import { createApiServer } from "./server.js";
import { hashAdminActivationCode } from "./admin-activation-code.js";

const servers: Server[] = [];
const TEST_ADMIN_ACTIVATION_PEPPER = "server-test-admin-activation-pepper-minimum-32-bytes";

async function startApi(options?: {
  authenticated?: boolean;
  query?: (sql: string, values?: unknown[]) => Promise<{ rows: Record<string, unknown>[] }>;
  rateLimitMaxRequests?: number;
  guardianLinkRequestRateLimitMaxRequests?: number;
  adminActivationCodeRateLimitMaxRequests?: number;
  readiness?: () => Promise<boolean>;
}) {
  const database: UserDatabase = {
    async withUser<T>(
      _subject: string,
      work: (db: Queryable, userId: string) => Promise<T>,
    ): Promise<T> {
      const db: Queryable = {
        query: options?.query ?? (async () => ({ rows: [] })),
      };
      return work(db, "10000000-0000-4000-8000-000000000001");
    },
    async withIdentity<T>(work: (db: Queryable) => Promise<T>): Promise<T> {
      const db: Queryable = {
        query: options?.query ?? (async () => ({ rows: [] })),
      };
      return work(db);
    },
  };
  const server = createApiServer({
    authenticator: {
      async authenticate(headers) {
        if (options?.authenticated === false || headers.authorization !== "Bearer valid-test-token") {
          throw new AuthenticationError("A valid session is required.");
        }
        return "test-identity-subject";
      },
    },
    database,
    adminActivationPepper: TEST_ADMIN_ACTIVATION_PEPPER,
    ...(options?.readiness ? { readiness: options.readiness } : {}),
    ...(options?.rateLimitMaxRequests === undefined
      ? {}
      : { rateLimitMaxRequests: options.rateLimitMaxRequests }),
    ...(options?.guardianLinkRequestRateLimitMaxRequests === undefined
      ? {}
      : { guardianLinkRequestRateLimitMaxRequests: options.guardianLinkRequestRateLimitMaxRequests }),
    ...(options?.adminActivationCodeRateLimitMaxRequests === undefined
      ? {}
      : { adminActivationCodeRateLimitMaxRequests: options.adminActivationCodeRateLimitMaxRequests }),
  });
  servers.push(server);
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  return {
    url: `http://127.0.0.1:${address.port}`,
    close: () => new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve())),
  };
}

afterEach(async () => {
  await Promise.all(servers.splice(0).map((server) =>
    new Promise<void>((resolve) => server.close(() => resolve())),
  ));
});

test("administrator activation PIN redeems only for its authenticated account and sends only a keyed digest to SQL", async () => {
  let statement = "";
  let values: unknown[] = [];
  const api = await startApi({
    query: async (sql, queryValues = []) => {
      statement = sql;
      values = queryValues;
      return { rows: [{ activated: true }] };
    },
  });
  const code = "24681357";
  const response = await fetch(`${api.url}/v1/admin/activation/redeem`, {
    method: "POST",
    headers: {
      authorization: "Bearer valid-test-token",
      "content-type": "application/json",
    },
    body: JSON.stringify({ code }),
  });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json().then((value: unknown) => {
    const body = value as { activated: boolean };
    return { activated: body.activated };
  }), { activated: true });
  assert.match(statement, /redeem_initial_school_admin_activation/);
  assert.equal(values[0], "10000000-0000-4000-8000-000000000001");
  assert.equal(values[1], hashAdminActivationCode(code, TEST_ADMIN_ACTIVATION_PEPPER));
  assert.notEqual(values[1], code);
});

test("administrator activation attempts are rate limited per authenticated identity", async () => {
  const api = await startApi({
    adminActivationCodeRateLimitMaxRequests: 1,
    query: async () => ({ rows: [{ activated: true }] }),
  });
  const sendActivation = () => fetch(`${api.url}/v1/admin/activation/redeem`, {
    method: "POST",
    headers: {
      authorization: "Bearer valid-test-token",
      "content-type": "application/json",
    },
    body: JSON.stringify({ code: "13572468" }),
  });
  const first = await sendActivation();
  const second = await sendActivation();
  assert.equal(first.status, 200);
  assert.equal(second.status, 429);
  assert.equal(
    (await second.json() as { code: string }).code,
    "ADMIN_ACTIVATION_RATE_LIMITED",
  );
});

test("malformed administrator activation codes are rejected before database access", async () => {
  let queried = false;
  const api = await startApi({
    query: async () => {
      queried = true;
      return { rows: [{ activated: true }] };
    },
  });
  const response = await fetch(`${api.url}/v1/admin/activation/redeem`, {
    method: "POST",
    headers: {
      authorization: "Bearer valid-test-token",
      "content-type": "application/json",
    },
    body: JSON.stringify({ code: "guessable" }),
  });
  assert.equal(response.status, 400);
  assert.equal(queried, false);
});


test("school administrator creates a single-use invitation and only its hash is sent to SQL", async () => {
  const schoolId = "10000000-0000-4000-8000-000000000001";
  let issuedValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values = []) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ active: true }] };
      if (sql.includes("issue_school_member_invitation")) {
        issuedValues = values;
        return { rows: [{
          invitationId: "30000000-0000-4000-8000-000000000003",
          expiresAt: "2026-12-11T12:00:00.000Z",
        }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/member-invitations`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ displayName: "Approved Guardian", role: "guardian" }),
  });
  assert.equal(response.status, 201);
  const body = await response.json() as Record<string, unknown>;
  assert.equal(body.displayName, "Approved Guardian");
  assert.equal(body.role, "guardian");
  assert.equal(body.oneTimeCode, true);
  assert.match(String(body.code), /^[A-Za-z0-9_-]{43}$/);
  assert.equal(issuedValues[0], schoolId);
  assert.equal(issuedValues[1], "10000000-0000-4000-8000-000000000001");
  assert.equal(issuedValues[2], "Approved Guardian");
  assert.equal(issuedValues[3], "guardian");
  assert.equal(issuedValues[4], null);
  assert.match(String(issuedValues[5]), /^[0-9a-f]{64}$/);
  assert.notEqual(issuedValues[5], body.code);
});

test("invitation redemption binds membership to the verified Firebase token subject", async () => {
  const code = "q".repeat(43);
  let statement = "";
  let values: unknown[] = [];
  const api = await startApi({
    query: async (sql, queryValues = []) => {
      statement = sql;
      values = queryValues;
      return { rows: [{ accepted: true }] };
    },
  });
  const response = await fetch(`${api.url}/v1/member-invitations/redeem`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ code }),
  });
  assert.equal(response.status, 200);
  const body = await response.json() as Record<string, unknown>;
  assert.equal(body.accepted, true);
  assert.equal(typeof body.requestId, "string");
  assert.match(statement, /redeem_school_member_invitation/);
  assert.equal(values[0], "test-identity-subject");
  assert.equal(values[1], createHash("sha256").update(code, "utf8").digest("hex"));
  assert.notEqual(values[1], code);
});

test("malformed school member invitation codes are rejected before database access", async () => {
  let queried = false;
  const api = await startApi({
    query: async () => {
      queried = true;
      return { rows: [{ accepted: true }] };
    },
  });
  const response = await fetch(`${api.url}/v1/member-invitations/redeem`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ code: "guessable" }),
  });
  assert.equal(response.status, 400);
  assert.equal(queried, false);
});

test("health endpoint is available without a user session", async () => {
  const api = await startApi({ authenticated: false });
  const response = await fetch(`${api.url}/health`);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json().then((x: unknown) => (x as { status: string }).status), "ok");
});

test("readiness endpoint reports not ready when database prerequisites fail", async () => {
  const api = await startApi({
    authenticated: false,
    readiness: async () => false,
  });
  const response = await fetch(`${api.url}/ready`);
  assert.equal(response.status, 503);
  assert.equal((await response.json() as { status: string }).status, "not_ready");
});

test("readiness endpoint reports ready only after its prerequisite check passes", async () => {
  const api = await startApi({
    authenticated: false,
    readiness: async () => true,
  });
  const response = await fetch(`${api.url}/ready`);
  assert.equal(response.status, 200);
  assert.equal((await response.json() as { status: string }).status, "ready");
});

test("API responses include defensive security headers", async () => {
  const api = await startApi({ authenticated: false });
  const response = await fetch(`${api.url}/health`);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("x-content-type-options"), "nosniff");
  assert.equal(response.headers.get("x-frame-options"), "DENY");
  assert.equal(response.headers.get("referrer-policy"), "no-referrer");
  assert.equal(
    response.headers.get("content-security-policy"),
    "default-src 'none'; frame-ancestors 'none'; base-uri 'none'",
  );
  assert.equal(response.headers.get("cache-control"), "no-store");
});

test("authenticated API requests are rate limited per verified account", async () => {
  const api = await startApi({
    rateLimitMaxRequests: 2,
    query: async () => ({
      rows: [{
        account_context: {
          user: { id: "10000000-0000-4000-8000-000000000001", display_name: "Synthetic Test Account", account_active: true },
          memberships: [],
        },
      }],
    }),
  });
  const headers = { authorization: "Bearer valid-test-token" };
  const first = await fetch(`${api.url}/v1/me`, { headers });
  const second = await fetch(`${api.url}/v1/me`, { headers });
  const third = await fetch(`${api.url}/v1/me`, { headers });
  assert.equal(first.status, 200);
  assert.equal(second.status, 200);
  assert.equal(third.status, 429);
  assert.equal((await third.json() as { code: string }).code, "RATE_LIMITED");
  assert.ok(Number(third.headers.get("retry-after")) >= 1);
});

test("guardian child-link submissions have a stricter per-account rate limit", async () => {
  const api = await startApi({ guardianLinkRequestRateLimitMaxRequests: 2 });
  const url = `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/guardians/link-requests`;
  const headers = {
    authorization: "Bearer valid-test-token",
    "content-type": "application/json",
  };
  const send = () => fetch(url, { method: "POST", headers, body: "{}" });
  const first = await send();
  const second = await send();
  const third = await send();
  assert.equal(first.status, 400);
  assert.equal(second.status, 400);
  assert.equal(third.status, 429);
  assert.equal(
    (await third.json() as { code: string }).code,
    "GUARDIAN_LINK_REQUEST_RATE_LIMITED",
  );
  assert.ok(Number(third.headers.get("retry-after")) >= 1);
});

test("private endpoints reject missing or invalid bearer tokens", async () => {
  const api = await startApi({ authenticated: false });
  const response = await fetch(`${api.url}/v1/me`);
  assert.equal(response.status, 401);
  const body = await response.json() as { code: string; requestId: string };
  assert.equal(body.code, "UNAUTHORIZED");
  assert.ok(body.requestId.length > 0);
});

test("account endpoint returns only the authenticated account context", async () => {
  const api = await startApi({
    query: async () => ({
      rows: [{
        account_context: {
          user: {
            id: "10000000-0000-4000-8000-000000000001",
            display_name: "Synthetic Test Account",
            account_active: true,
          },
          memberships: [],
        },
      }],
    }),
  });
  const response = await fetch(`${api.url}/v1/me`, {
    headers: { authorization: "Bearer valid-test-token" },
  });
  assert.equal(response.status, 200);
  const body = await response.json() as {
    user: { id: string; display_name: string; account_active: boolean };
    memberships: unknown[];
  };
  assert.equal(body.user.id, "10000000-0000-4000-8000-000000000001");
  assert.equal(body.user.display_name, "Synthetic Test Account");
  assert.equal(body.user.account_active, true);
  assert.deepEqual(body.memberships, []);
});

test("invalid school identifiers are rejected before database access", async () => {
  let queried = false;
  const api = await startApi({
    query: async () => {
      queried = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/not-a-uuid/classes`, {
    headers: { authorization: "Bearer valid-test-token" },
  });
  assert.equal(response.status, 400);
  assert.equal(queried, false);
});

test("attendance endpoint rejects client-supplied actor identity", async () => {
  let queried = false;
  const api = await startApi({
    query: async () => {
      queried = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/attendance/sync`,
    {
      method: "POST",
      headers: {
        authorization: "Bearer valid-test-token",
        "content-type": "application/json",
      },
      body: JSON.stringify({
        operations: [{
          operationId: "10000000-0000-4000-8000-000000000071",
          classId: "10000000-0000-4000-8000-000000000041",
          studentId: "10000000-0000-4000-8000-000000000051",
          attendanceDate: "2026-12-01",
          status: "present",
          actorUserId: "spoofed-user",
          deviceRecordedAt: "2026-12-01T08:00:00.000Z",
        }],
      }),
    },
  );
  assert.equal(response.status, 400);
  assert.equal(queried, false);
});

test("attendance history rejects impossible calendar dates", async () => {
  let queried = false;
  const api = await startApi({
    query: async () => {
      queried = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/attendance?date=2026-02-30`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 400);
  assert.equal(queried, false);
});

test("attendance history uses the authenticated school membership", async () => {
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.attendance_records")) {
        return { rows: [{ id: "20000000-0000-4000-8000-000000000071", status: "present" }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/attendance?date=2026-12-01`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as { items: Array<{ status: string }> };
  assert.equal(body.items[0]?.status, "present");
});

test("guardian can request recent attendance for one linked child without a date", async () => {
  let capturedSql = "";
  let capturedValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.attendance_records")) {
        capturedSql = sql;
        capturedValues = values ?? [];
        return { rows: [{ id: "20000000-0000-4000-8000-000000000071", studentId: "20000000-0000-4000-8000-000000000051", status: "present" }] };
      }
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const studentId = "20000000-0000-4000-8000-000000000051";
  const response = await fetch(
    `${api.url}/v1/schools/${schoolId}/attendance?studentId=${studentId}`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as { items: Array<{ status: string }> };
  assert.equal(body.items[0]?.status, "present");
  assert.match(capturedSql, /student_id = \$2/);
  assert.match(capturedSql, /ORDER BY attendance_date DESC, id DESC/);
  assert.deepEqual(capturedValues, [schoolId, studentId, 201]);
});

test("non-guardian cannot request unfiltered recent attendance history", async () => {
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      throw new Error("Attendance query must not run without a date for staff.");
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/attendance`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 400);
});

test("attendance history returns a bounded page and next cursor", async () => {
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.attendance_records")) {
        return {
          rows: [
            { id: "20000000-0000-4000-8000-000000000071", status: "present" },
            { id: "20000000-0000-4000-8000-000000000072", status: "absent" },
          ],
        };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/attendance?date=2026-12-01&limit=1`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as {
    items: Array<{ id: string }>;
    nextCursor: string | null;
  };
  assert.equal(body.items.length, 1);
  assert.equal(body.nextCursor, "20000000-0000-4000-8000-000000000071");
});

test("attendance history binds optional class and cursor parameters safely", async () => {
  let capturedSql = "";
  let capturedValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.attendance_records")) {
        capturedSql = sql;
        capturedValues = values ?? [];
        return { rows: [] };
      }
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const classId = "10000000-0000-4000-8000-000000000041";
  const cursor = "20000000-0000-4000-8000-000000000071";
  const response = await fetch(
    `${api.url}/v1/schools/${schoolId}/attendance?date=2026-12-01&classId=${classId}&cursor=${cursor}&limit=25`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  assert.match(capturedSql, /class_id = \$3/);
  assert.match(capturedSql, /id > \$4::uuid/);
  assert.match(capturedSql, /LIMIT \$5/);
  assert.deepEqual(capturedValues, [schoolId, "2026-12-01", classId, cursor, 26]);
});

test("school administrator can record a manual fee payment with server-derived identity", async () => {
  const statements: string[] = [];
  const api = await startApi({
    query: async (sql) => {
      statements.push(sql);
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("FROM public.sync_operation_receipts")) return { rows: [] };
      if (sql.includes("INSERT INTO public.fee_payments")) return { rows: [{ id: "20000000-0000-4000-8000-000000000101" }] };
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/fees/payments/sync`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        operationId: "10000000-0000-4000-8000-000000000101",
        invoiceId: "10000000-0000-4000-8000-000000000091",
        amountPaidPesewas: 25000,
        paymentMethod: "mobile_money_manual",
        referenceNote: "MoMo ref 123",
        receivedAtDevice: "2026-12-02T09:00:00.000Z",
      }),
    },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as { status: string; receiptNumber: string };
  assert.equal(body.status, "accepted");
  assert.equal(body.receiptNumber, "RCPT-10000000-0000-4000-8000-000000000101");
  assert.ok(statements.some((sql) => sql.includes("INSERT INTO public.fee_payments")));
});

test("guardians cannot record fee payments", async () => {
  let attemptedInsert = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.fee_payments")) attemptedInsert = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/fees/payments/sync`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        operationId: "10000000-0000-4000-8000-000000000101",
        invoiceId: "10000000-0000-4000-8000-000000000091",
        amountPaidPesewas: 25000,
        paymentMethod: "cash",
        receivedAtDevice: "2026-12-02T09:00:00.000Z",
      }),
    },
  );
  assert.equal(response.status, 403);
  assert.equal(attemptedInsert, false);
});


test("school administrator can review recorded fee payments with pagination", async () => {
  let capturedSql = "";
  let capturedValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("FROM public.fee_payments fp") && sql.includes('AS "paymentId"')) {
        capturedSql = sql;
        capturedValues = values ?? [];
        return { rows: [
          {
            paymentId: "20000000-0000-4000-8000-000000000101",
            invoiceId: "30000000-0000-4000-8000-000000000101",
            invoiceNumber: "INV-001",
            studentId: "40000000-0000-4000-8000-000000000101",
            studentName: "Synthetic Learner",
            amountPaidPesewas: "12550",
            paymentMethod: "cash",
            receiptNumber: "RCPT-001",
            referenceNote: null,
            serverCreatedAt: new Date("2026-12-02T10:00:00.000Z"),
            reversalId: null,
            amountReversedPesewas: null,
            reversalReason: null,
            reversedAt: null,
            isReversed: false,
          },
          {
            paymentId: "20000000-0000-4000-8000-000000000102",
            invoiceId: "30000000-0000-4000-8000-000000000101",
            invoiceNumber: "INV-001",
            studentId: "40000000-0000-4000-8000-000000000101",
            studentName: "Synthetic Learner",
            amountPaidPesewas: "5000",
            paymentMethod: "cash",
            receiptNumber: "RCPT-002",
            referenceNote: null,
            serverCreatedAt: new Date("2026-12-02T09:00:00.000Z"),
            reversalId: "50000000-0000-4000-8000-000000000101",
            amountReversedPesewas: "5000",
            reversalReason: "Duplicate entry",
            reversedAt: new Date("2026-12-02T11:00:00.000Z"),
            isReversed: true,
          },
        ] };
      }
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const response = await fetch(
    `${api.url}/v1/schools/${schoolId}/fees/payments?limit=1&cursor=2026-12-01T09%3A00%3A00.000Z%7C20000000-0000-4000-8000-000000000099`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as {
    items: Array<{ paymentId: string; isReversed: boolean }>;
    nextCursor: string | null;
  };
  assert.equal(body.items.length, 1);
  assert.equal(body.items[0]?.paymentId, "20000000-0000-4000-8000-000000000101");
  assert.equal(body.items[0]?.isReversed, false);
  assert.ok(body.nextCursor?.endsWith("|20000000-0000-4000-8000-000000000101"));
  assert.match(capturedSql, /LEFT JOIN public\.fee_payment_reversals/);
  assert.deepEqual(capturedValues, [
    schoolId,
    "2026-12-01T09:00:00.000Z",
    "20000000-0000-4000-8000-000000000099",
    2,
  ]);
});

test("guardians cannot review the school-wide fee payment ledger", async () => {
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/fees/payments`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 403);
  assert.equal((await response.json() as { code: string }).code, "FEE_PAYMENT_ACCESS_DENIED");
});

test("school administrator can reverse a payment with a required reason and audit record", async () => {
  const statements: string[] = [];
  let auditValues: unknown[] | undefined;
  const api = await startApi({
    query: async (sql, values) => {
      statements.push(sql);
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("FROM public.sync_operation_receipts")) return { rows: [] };
      if (sql.includes("FROM public.fee_payments fp")) {
        return { rows: [{
          invoiceId: "30000000-0000-4000-8000-000000000101",
          amountPaidPesewas: "12550",
          receiptNumber: "RCPT-ORIGINAL-001",
        }] };
      }
      if (sql.includes("FROM public.fee_payment_reversals")) return { rows: [] };
      if (sql.includes("INSERT INTO public.fee_payment_reversals")) {
        return { rows: [{ reversalId: "50000000-0000-4000-8000-000000000101" }] };
      }
      if (sql.includes("INSERT INTO public.audit_events")) auditValues = values ?? [];
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/fees/payments/20000000-0000-4000-8000-000000000101/reversals`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        operationId: "60000000-0000-4000-8000-000000000101",
        reason: "Duplicate manual entry",
      }),
    },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as { status: string; amountReversedPesewas: number; receiptNumber: string };
  assert.equal(body.status, "accepted");
  assert.equal(body.amountReversedPesewas, 12550);
  assert.equal(body.receiptNumber, "RCPT-ORIGINAL-001");
  assert.ok(statements.some((sql) => sql.includes("INSERT INTO public.fee_payment_reversals")));
  assert.ok(statements.some((sql) => sql.includes("INSERT INTO public.sync_operation_receipts")));
  assert.equal(auditValues?.[2], "20000000-0000-4000-8000-000000000101");
});

test("guardians cannot reverse a recorded fee payment", async () => {
  let attemptedMutation = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("fee_payment_reversals")) attemptedMutation = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/fees/payments/20000000-0000-4000-8000-000000000101/reversals`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        operationId: "60000000-0000-4000-8000-000000000101",
        reason: "Duplicate manual entry",
      }),
    },
  );
  assert.equal(response.status, 403);
  assert.equal(attemptedMutation, false);
});

test("invoice balances are calculated net of full payment reversals", async () => {
  let invoiceSql = "";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.fee_invoices")) {
        invoiceSql = sql;
        return { rows: [{
          invoiceNumber: "INV-001",
          amountDuePesewas: "125000",
          amountPaidPesewas: "0",
          balancePesewas: "125000",
        }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/fees/invoices`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as { items: Array<{ balancePesewas: string }> };
  assert.equal(body.items[0]?.balancePesewas, "125000");
  assert.match(invoiceSql, /fee_payment_reversals/);
  assert.match(invoiceSql, /fp\.amount_paid_pesewas - COALESCE\(fpr\.amount_reversed_pesewas, 0\)/);
});

test("school administrator can view invoice balances", async () => {
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.fee_invoices")) {
        return { rows: [{ invoiceNumber: "INV-001", amountDuePesewas: "125000", amountPaidPesewas: "50000", balancePesewas: "75000" }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/fees/invoices`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as { items: Array<{ balancePesewas: string }> };
  assert.equal(body.items[0]?.balancePesewas, "75000");
});

test("school administrator can issue an invoice with server-derived school and creator", async () => {
  let insertValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("academic_period_is_active")) return { rows: [{ academic_period_is_active: true }] };
      if (sql.includes("INSERT INTO public.fee_invoices")) {
        insertValues = values ?? [];
        return { rows: [{ invoiceId: String(insertValues[0]), invoiceNumber: String(insertValues[5]), status: "issued" }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/fees/invoices`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        studentId: "10000000-0000-4000-8000-000000000051",
        academicYearId: "10000000-0000-4000-8000-000000000021",
        termId: "10000000-0000-4000-8000-000000000031",
        description: "Term 1 tuition",
        amountDuePesewas: 125000,
        dueDate: "2027-01-15",
      }),
    },
  );
  assert.equal(response.status, 201);
  const body = await response.json() as { invoiceNumber: string; status: string };
  assert.equal(body.status, "issued");
  assert.match(body.invoiceNumber, /^INV-/);
  assert.equal(insertValues[1], "10000000-0000-4000-8000-000000000001");
  assert.equal(insertValues[9], "10000000-0000-4000-8000-000000000001");
});

test("school administrators cannot issue fee invoices for archived academic periods", async () => {
  let attemptedInsert = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("academic_period_is_active")) return { rows: [] };
      if (sql.includes("INSERT INTO public.fee_invoices")) attemptedInsert = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/fees/invoices`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        studentId: "10000000-0000-4000-8000-000000000051",
        academicYearId: "10000000-0000-4000-8000-000000000021",
        termId: "10000000-0000-4000-8000-000000000031",
        description: "Term 1 tuition",
        amountDuePesewas: 125000,
      }),
    },
  );
  assert.equal(response.status, 409);
  assert.equal(attemptedInsert, false);
});

test("guardians cannot issue fee invoices", async () => {
  let attemptedInsert = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.fee_invoices")) attemptedInsert = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/fees/invoices`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        studentId: "10000000-0000-4000-8000-000000000051",
        academicYearId: "10000000-0000-4000-8000-000000000021",
        termId: "10000000-0000-4000-8000-000000000031",
        description: "Term 1 tuition",
        amountDuePesewas: 125000,
      }),
    },
  );
  assert.equal(response.status, 403);
  assert.equal(attemptedInsert, false);
});


test("guardian linked-children endpoint returns only verified links for the signed-in guardian", async () => {
  let childQuery = "";
  let childValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.guardian_student_links")) {
        childQuery = sql;
        childValues = values ?? [];
        return { rows: [{
          studentId: "20000000-0000-4000-8000-000000000051",
          studentName: "Test Learner",
          admissionNumber: "LOJ-001",
        }] };
      }
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const response = await fetch(
    `${api.url}/v1/schools/${schoolId}/guardians/children`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as { items: Array<{ studentId: string; studentName: string }> };
  assert.equal(body.items.length, 1);
  assert.equal(body.items[0]?.studentId, "20000000-0000-4000-8000-000000000051");
  assert.match(childQuery, /gsl\.guardian_user_id = \$2/);
  assert.match(childQuery, /gsl\.verification_status = 'verified'/);
  assert.deepEqual(childValues, [schoolId, "10000000-0000-4000-8000-000000000001"]);
});

test("non-guardian cannot list linked children", async () => {
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/guardians/children`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 403);
});

test("guardian announcements include whole-school notices and only verified child-class notices", async () => {
  let listQuery = "";
  let listValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.school_announcements")) {
        listQuery = sql;
        listValues = values ?? [];
        return { rows: [{ id: "20000000-0000-4000-8000-000000000071", title: "School notice" }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/announcements`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as { items: { title: string }[] };
  assert.equal(body.items[0]?.title, "School notice");
  assert.ok(listQuery.includes("WHERE school_id = $1"));
  assert.ok(listQuery.includes("$3 = 'guardian'"));
  assert.ok(listQuery.includes("$3 = 'student'"));
  assert.ok(listQuery.includes("public.is_linked_student(st.school_id, st.id)"));
  assert.ok(listQuery.includes("gsl.verification_status = 'verified'"));
  assert.ok(listQuery.includes("st.class_id = public.school_announcements.class_id"));
  assert.ok(listQuery.includes("class_id IS NULL"));
  assert.ok(listQuery.includes("LIMIT 100"));
  assert.deepEqual(listValues, [
    "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000001",
    "guardian",
  ]);
});

test("student announcements include whole-school notices and only their verified class notices", async () => {
  let listQuery = "";
  let listValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "student" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.school_announcements")) {
        listQuery = sql;
        listValues = values ?? [];
        return { rows: [{ id: "20000000-0000-4000-8000-000000000071", title: "Class notice" }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/announcements`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  assert.ok(listQuery.includes("$3 = 'student'"));
  assert.ok(listQuery.includes("public.is_linked_student(st.school_id, st.id)"));
  assert.ok(listQuery.includes("st.class_id = public.school_announcements.class_id"));
  assert.ok(listQuery.includes("class_id IS NULL"));
  assert.deepEqual(listValues, [
    "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000001",
    "student",
  ]);
});

test("guardian homework is restricted to active classes of verified linked children", async () => {
  let listQuery = "";
  let listValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.class_homework")) {
        listQuery = sql;
        listValues = values ?? [];
        return { rows: [{ id: "20000000-0000-4000-8000-000000000081", title: "Math homework" }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/homework`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  assert.ok(listQuery.includes("gsl.guardian_user_id = $2"));
  assert.ok(listQuery.includes("gsl.verification_status = 'verified'"));
  assert.ok(listQuery.includes("st.student_status = 'active'"));
  assert.ok(listQuery.includes("st.class_id = public.class_homework.class_id"));
  assert.ok(listQuery.includes("LIMIT 100"));
  assert.deepEqual(listValues, [
    "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000001",
    "guardian",
  ]);
});

test("student homework is restricted to the student's verified class", async () => {
  let listQuery = "";
  let listValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "student" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.class_homework")) {
        listQuery = sql;
        listValues = values ?? [];
        return { rows: [] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/homework`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  assert.ok(listQuery.includes("$3 = 'student'"));
  assert.ok(listQuery.includes("public.is_linked_student(st.school_id, st.id)"));
  assert.ok(listQuery.includes("st.class_id = public.class_homework.class_id"));
  assert.deepEqual(listValues, [
    "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000001",
    "student",
  ]);
});


test("teacher can publish an announcement only to a class and server derives creator", async () => {
  let insertValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.school_announcements")) {
        insertValues = values ?? [];
        return { rows: [{ id: "20000000-0000-4000-8000-000000000071", title: "Class update" }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    "http://127.0.0.1:" + (new URL(api.url).port) + "/v1/schools/10000000-0000-4000-8000-000000000001/announcements",
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        classId: "10000000-0000-4000-8000-000000000041",
        title: "Class update",
        body: "Bring your exercise books.",
        createdBy: "spoofed-user",
      }),
    },
  );
  assert.equal(response.status, 201);
  assert.equal(insertValues[4], "10000000-0000-4000-8000-000000000001");
});

test("teacher cannot publish a school-wide announcement", async () => {
  let attemptedInsert = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.school_announcements")) attemptedInsert = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/announcements`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ title: "All school", body: "Important notice" }),
    },
  );
  assert.equal(response.status, 403);
  assert.equal(attemptedInsert, false);
});

test("guardian cannot publish homework", async () => {
  let attemptedInsert = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.class_homework")) attemptedInsert = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/homework`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        classId: "10000000-0000-4000-8000-000000000041",
        title: "Math",
        instructions: "Complete page 10.",
        dueDate: "2026-12-08",
      }),
    },
  );
  assert.equal(response.status, 403);
  assert.equal(attemptedInsert, false);
});

test("homework publishing rejects impossible due dates before database access", async () => {
  let queried = false;
  const api = await startApi({
    query: async () => {
      queried = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/homework`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        classId: "10000000-0000-4000-8000-000000000041",
        title: "Math",
        instructions: "Complete page 10.",
        dueDate: "2026-02-30",
      }),
    },
  );
  assert.equal(response.status, 400);
  assert.equal(queried, false);
});


test("guardian must select a child before requesting published results", async () => {
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      throw new Error("Results query must not run without a selected child.");
    },
  });
  const response = await fetch(
    "http://127.0.0.1:" + (new URL(api.url).port) +
      "/v1/schools/10000000-0000-4000-8000-000000000001/results",
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 400);
  const body = await response.json() as { code: string };
  assert.equal(body.code, "STUDENT_ID_REQUIRED");
});

test("guardian results query is scoped to selected child and optional term", async () => {
  let capturedSql = "";
  let capturedValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.student_results")) {
        capturedSql = sql;
        capturedValues = values ?? [];
        return { rows: [{ id: "20000000-0000-4000-8000-000000000071", status: "published" }] };
      }
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const studentId = "20000000-0000-4000-8000-000000000051";
  const termId = "30000000-0000-4000-8000-000000000041";
  const response = await fetch(
    `${api.url}/v1/schools/${schoolId}/results?studentId=${studentId}&termId=${termId}`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as { items: Array<{ status: string }> };
  assert.equal(body.items[0]?.status, "published");
  assert.match(capturedSql, /r.student_id = \$2/);
  assert.match(capturedSql, /r.term_id = \$3/);
  assert.match(capturedSql, /CASE WHEN \d+::text = 'guardian' THEN NULL ELSE r\.recorded_by::text END AS "recordedBy"/);
  assert.deepEqual(capturedValues, [schoolId, studentId, termId, "guardian"]);
});

test("assigned teacher can enter a draft result for database assignment checks", async () => {
  let insertSql = "";
  let insertValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("academic_period_is_active")) return { rows: [{ academic_period_is_active: true }] };
      if (sql.includes("INSERT INTO public.student_results")) {
        insertSql = sql;
        insertValues = values ?? [];
        return { rows: [{ id: "20000000-0000-4000-8000-000000000071", status: "draft" }] };
      }
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const payload = {
    operationId: "40000000-0000-4000-8000-000000000001",
    studentId: "10000000-0000-4000-8000-000000000051",
    classId: "10000000-0000-4000-8000-000000000041",
    subjectId: "10000000-0000-4000-8000-000000000081",
    termId: "30000000-0000-4000-8000-000000000033",
    assessmentName: "Mid-term test",
    score: 18,
    maximumScore: 20,
    teacherComment: "Good work",
  };
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/results`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify(payload),
  });
  assert.equal(response.status, 201);
  assert.match(insertSql, /INSERT INTO public.student_results/);
  assert.deepEqual(insertValues.slice(0, 10), [
    schoolId, payload.studentId, payload.classId, payload.subjectId,
    payload.termId, payload.assessmentName, payload.score,
    payload.maximumScore, payload.teacherComment, "draft",
  ]);
  assert.equal(insertValues[11], payload.operationId);
  assert.match(insertSql, /ON CONFLICT \(school_id, operation_id\) DO NOTHING/);
});

test("results cannot be entered for archived or inactive academic records", async () => {
  let attemptedInsert = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("academic_period_is_active")) return { rows: [] };
      if (sql.includes("INSERT INTO public.student_results")) attemptedInsert = true;
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/results`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({
      operationId: "40000000-0000-4000-8000-000000000002",
      studentId: "10000000-0000-4000-8000-000000000051",
      classId: "10000000-0000-4000-8000-000000000041",
      subjectId: "10000000-0000-4000-8000-000000000081",
      termId: "30000000-0000-4000-8000-000000000033",
      assessmentName: "Mid-term test",
      score: 18,
      maximumScore: 20,
    }),
  });
  assert.equal(response.status, 409);
  assert.equal(attemptedInsert, false);
});

test("assigned staff can update only an existing draft and may publish it", async () => {
  let updateSql = "";
  let updateValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("UPDATE public.student_results")) {
        updateSql = sql;
        updateValues = values ?? [];
        return { rows: [{ id: "20000000-0000-4000-8000-000000000071", status: "published" }] };
      }
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const resultId = "20000000-0000-4000-8000-000000000071";
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/results/${resultId}`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ assessmentName: "Mid-term", score: 19, maximumScore: 20, teacherComment: "Excellent", status: "published" }),
  });
  assert.equal(response.status, 200);
  assert.match(updateSql, /result_status = 'draft'/);
  assert.match(updateSql, /published_at = CASE WHEN \$7 = 'published'/);
  assert.deepEqual(updateValues, [schoolId, resultId, "Mid-term", 19, 20, "Excellent", "published"]);
});

test("invalid draft result update is rejected before database write", async () => {
  let updated = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("UPDATE public.student_results")) updated = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/results/20000000-0000-4000-8000-000000000071`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ assessmentName: "Bad score", score: 21, maximumScore: 20, status: "published" }),
  });
  assert.equal(response.status, 400);
  assert.equal(updated, false);
});

test("guardian cannot enter student results", async () => {
  let attemptedInsert = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.student_results")) attemptedInsert = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    "http://127.0.0.1:" + (new URL(api.url).port) +
      "/v1/schools/10000000-0000-4000-8000-000000000001/results",
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        studentId: "10000000-0000-4000-8000-000000000051",
        classId: "10000000-0000-4000-8000-000000000041",
        subjectId: "10000000-0000-4000-8000-000000000081",
        termId: "30000000-0000-4000-8000-000000000033",
        assessmentName: "Test",
        score: 10,
        maximumScore: 10,
      }),
    },
  );
  assert.equal(response.status, 403);
  assert.equal(attemptedInsert, false);
});

test("student result entry rejects scores above maximum before database access", async () => {
  let queried = false;
  const api = await startApi({
    query: async () => {
      queried = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/results`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({
        studentId: "10000000-0000-4000-8000-000000000051",
        classId: "10000000-0000-4000-8000-000000000041",
        subjectId: "10000000-0000-4000-8000-000000000081",
        termId: "30000000-0000-4000-8000-000000000033",
        assessmentName: "Test",
        score: 11,
        maximumScore: 10,
      }),
    },
  );
  assert.equal(response.status, 400);
  assert.equal(queried, false);
});

test("teacher result-entry choices are restricted to assigned classes and class-specific subjects", async () => {
  const queries: string[] = [];
  let subjectQuery = "";
  let subjectValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      queries.push(sql);
      if (sql.includes("FROM public.subjects sub")) {
        subjectQuery = sql;
        subjectValues = values ?? [];
      }
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("FROM public.school_classes sc")) return { rows: [{ id: "20000000-0000-4000-8000-000000000041", name: "Primary 4" }] };
      if (sql.includes("FROM public.students st")) return { rows: [{ id: "20000000-0000-4000-8000-000000000051", classId: "20000000-0000-4000-8000-000000000041" }] };
      if (sql.includes("FROM public.subjects sub")) return { rows: [{ id: "20000000-0000-4000-8000-000000000061", name: "Mathematics" }] };
      if (sql.includes("FROM public.terms t")) return { rows: [{ id: "20000000-0000-4000-8000-000000000071", name: "Term 1" }] };
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/results/options?classId=20000000-0000-4000-8000-000000000041`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 200);
  const body = await response.json() as { classes: unknown[]; students: unknown[]; subjects: unknown[]; terms: unknown[] };
  assert.equal(body.classes.length, 1);
  assert.equal(body.students.length, 1);
  assert.equal(body.subjects.length, 1);
  assert.equal(body.terms.length, 1);
  assert.ok(queries.some((sql) => sql.includes("ta.staff_user_id = $3") && sql.includes("ta.assignment_status = 'active'")));
  assert.match(subjectQuery, /ta\.class_id = \$4/);
  assert.match(subjectQuery, /ta\.academic_year_id = sc\.academic_year_id/);
  assert.deepEqual(subjectValues, [
    "10000000-0000-4000-8000-000000000001",
    "teacher",
    "10000000-0000-4000-8000-000000000001",
    "20000000-0000-4000-8000-000000000041",
  ]);
});

test("guardians cannot load teacher result-entry choices", async () => {
  let loadedChoices = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      loadedChoices = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/results/options`,
    { headers: { authorization: "Bearer valid-test-token" } },
  );
  assert.equal(response.status, 403);
  assert.equal(loadedChoices, false);
});

test("guardians cannot use staff roster endpoints", async () => {
  let rosterRead = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("public.school_classes") || sql.includes("public.students")) rosterRead = true;
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  for (const resource of ["classes", "students"]) {
    const response = await fetch(
      `${api.url}/v1/schools/${schoolId}/${resource}`,
      { headers: { authorization: "Bearer valid-test-token" } },
    );
    assert.equal(response.status, 403, `${resource} should be staff-only`);
  }
  assert.equal(rosterRead, false);
});

test("staff roster endpoints accept an authorized school administrator", async () => {
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("FROM public.school_classes")) return { rows: [{ id: "20000000-0000-4000-8000-000000000041" }] };
      if (sql.includes("FROM public.students")) return { rows: [{ id: "20000000-0000-4000-8000-000000000051" }] };
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  for (const resource of ["classes", "students"]) {
    const response = await fetch(
      `${api.url}/v1/schools/${schoolId}/${resource}`,
      { headers: { authorization: "Bearer valid-test-token" } },
    );
    assert.equal(response.status, 200, `${resource} should load for a school administrator`);
  }
});

test("academic setup read endpoints scope records to the requested school", async () => {
  const captured: Array<{ sql: string; values?: unknown[] }> = [];
  const api = await startApi({
    query: async (sql, values) => {
      captured.push(values === undefined ? { sql } : { sql, values });
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("FROM public.academic_years")) return { rows: [{ id: "20000000-0000-4000-8000-000000000001", name: "2026/2027" }] };
      if (sql.includes("FROM public.terms")) return { rows: [{ id: "20000000-0000-4000-8000-000000000002", name: "Term 1" }] };
      if (sql.includes("FROM public.subjects")) return { rows: [{ id: "20000000-0000-4000-8000-000000000003", name: "English" }] };
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const headers = { authorization: "Bearer valid-test-token" };
  const years = await fetch(`${api.url}/v1/schools/${schoolId}/academic-years`, { headers });
  assert.equal(years.status, 200);
  assert.equal((await years.json() as { items: unknown[] }).items.length, 1);

  const yearId = "20000000-0000-4000-8000-000000000001";
  const terms = await fetch(`${api.url}/v1/schools/${schoolId}/terms?academicYearId=${yearId}`, { headers });
  assert.equal(terms.status, 200);
  assert.equal((await terms.json() as { items: unknown[] }).items.length, 1);

  const subjects = await fetch(`${api.url}/v1/schools/${schoolId}/subjects`, { headers });
  assert.equal(subjects.status, 200);
  assert.equal((await subjects.json() as { items: unknown[] }).items.length, 1);

  for (const call of captured.filter((entry) => /FROM public\.(academic_years|terms|subjects)/.test(entry.sql))) {
    assert.match(call.sql, /WHERE school_id = \$1/);
    assert.equal(call.values?.[0], schoolId);
  }
  const termCall = captured.find((entry) => entry.sql.includes("FROM public.terms"));
  assert.deepEqual(termCall?.values, [schoolId, false, yearId]);
});

test("guardians may read academic years and terms but not the staff subject catalogue", async () => {
  let subjectCatalogueRead = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("FROM public.subjects")) subjectCatalogueRead = true;
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const headers = { authorization: "Bearer valid-test-token" };
  for (const resource of ["academic-years", "terms"]) {
    const response = await fetch(`${api.url}/v1/schools/${schoolId}/${resource}`, { headers });
    assert.equal(response.status, 200);
  }
  const subjects = await fetch(`${api.url}/v1/schools/${schoolId}/subjects`, { headers });
  assert.equal(subjects.status, 403);
  assert.equal(subjectCatalogueRead, false);
});

test("academic setup endpoints reject malformed school and year identifiers before reads", async () => {
  let queried = false;
  const api = await startApi({
    query: async () => {
      queried = true;
      return { rows: [] };
    },
  });
  const headers = { authorization: "Bearer valid-test-token" };
  const invalidSchool = await fetch(`${api.url}/v1/schools/nope/academic-years`, { headers });
  assert.equal(invalidSchool.status, 400);
  const invalidYear = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/terms?academicYearId=nope`,
    { headers },
  );
  assert.equal(invalidYear.status, 400);
  assert.equal(queried, false);
});

test("academic structure creation is school-admin only and uses validated school-scoped inserts", async () => {
  const captured: Array<{ sql: string; values?: unknown[] }> = [];
  const api = await startApi({
    query: async (sql, values) => {
      captured.push(values === undefined ? { sql } : { sql, values });
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.academic_years")) return { rows: [{ id: "20000000-0000-4000-8000-000000000001", name: "2026/2027" }] };
      if (sql.includes("INSERT INTO public.terms")) return { rows: [{ id: "20000000-0000-4000-8000-000000000002", name: "Term 1" }] };
      if (sql.includes("INSERT INTO public.school_classes")) return { rows: [{ id: "20000000-0000-4000-8000-000000000003", name: "JHS 1" }] };
      if (sql.includes("INSERT INTO public.subjects")) return { rows: [{ id: "20000000-0000-4000-8000-000000000004", name: "English" }] };
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const headers = { authorization: "Bearer valid-test-token", "content-type": "application/json" };
  const requests: Array<[string, Record<string, unknown>]> = [
    [`/v1/schools/${schoolId}/academic-years`, { name: "2026/2027", startDate: "2026-09-01", endDate: "2027-07-31" }],
    [`/v1/schools/${schoolId}/terms`, { academicYearId: "20000000-0000-4000-8000-000000000001", name: "Term 1", startDate: "2026-09-01", endDate: "2026-12-15" }],
    [`/v1/schools/${schoolId}/classes`, { academicYearId: "20000000-0000-4000-8000-000000000001", name: "JHS 1", streamName: "A" }],
    [`/v1/schools/${schoolId}/subjects`, { name: "English", code: "eng" }],
  ];
  for (const [path, payload] of requests) {
    const response = await fetch(`${api.url}${path}`, { method: "POST", headers, body: JSON.stringify(payload) });
    const responseText = await response.text();
    assert.equal(response.status, 201, `${path}: ${responseText}`);
  }
  const writes = captured.filter((entry) => /INSERT INTO public\.(academic_years|terms|school_classes|subjects)/.test(entry.sql));
  assert.equal(writes.length, 4);
  for (const write of writes) assert.equal(write.values?.[0], schoolId);
  assert.deepEqual(writes[3]?.values, [schoolId, "English", "ENG"]);
});


test("archived academic years cannot receive new terms or classes", async () => {
  const insertSql: Record<string, string> = {};
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.terms")) {
        insertSql.terms = sql;
        return { rows: [] };
      }
      if (sql.includes("INSERT INTO public.school_classes")) {
        insertSql.classes = sql;
        return { rows: [] };
      }
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const headers = { authorization: "Bearer valid-test-token", "content-type": "application/json" };
  const term = await fetch(`${api.url}/v1/schools/${schoolId}/terms`, {
    method: "POST",
    headers,
    body: JSON.stringify({
      academicYearId: "20000000-0000-4000-8000-000000000001",
      name: "Term 1",
      startDate: "2026-09-01",
      endDate: "2026-12-15",
    }),
  });
  assert.equal(term.status, 409);
  assert.equal((await term.json() as { code: string }).code, "TERM_OUTSIDE_ACADEMIC_YEAR");

  const schoolClass = await fetch(`${api.url}/v1/schools/${schoolId}/classes`, {
    method: "POST",
    headers,
    body: JSON.stringify({
      academicYearId: "20000000-0000-4000-8000-000000000001",
      name: "JHS 1",
      streamName: "A",
    }),
  });
  assert.equal(schoolClass.status, 409);
  assert.equal((await schoolClass.json() as { code: string }).code, "ACADEMIC_YEAR_NOT_ACTIVE");
  for (const sql of Object.values(insertSql)) {
    assert.match(sql, /ay\.archived_at IS NULL/);
    assert.match(sql, /FOR UPDATE/);
  }
});

test("school administrators can archive and reactivate academic records without deleting them", async () => {
  const captured: string[] = [];
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.startsWith("UPDATE public.")) {
        captured.push(sql);
        return { rows: [{ id: "20000000-0000-4000-8000-000000000001" }] };
      }
      if (sql.includes("INSERT INTO public.audit_events")) {
        captured.push(sql);
        return { rows: [] };
      }
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const recordId = "20000000-0000-4000-8000-000000000001";
  const headers = { authorization: "Bearer valid-test-token", "content-type": "application/json" };
  for (const type of ["academic-years", "terms", "classes", "subjects"]) {
    const archived = await fetch(`${api.url}/v1/schools/${schoolId}/academic-records/${type}/${recordId}`, {
      method: "PATCH", headers, body: JSON.stringify({ archived: true }),
    });
    assert.equal(archived.status, 200, await archived.text());
    const reactivated = await fetch(`${api.url}/v1/schools/${schoolId}/academic-records/${type}/${recordId}`, {
      method: "PATCH", headers, body: JSON.stringify({ archived: false }),
    });
    assert.equal(reactivated.status, 200, await reactivated.text());
  }
  assert.equal(captured.filter((sql) => sql.startsWith("UPDATE public.")).length, 8);
  assert.equal(captured.filter((sql) => sql.includes("INSERT INTO public.audit_events")).length, 8);
  assert.ok(captured.some((sql) => sql.includes("SET archived_at = now()")));
  assert.ok(captured.some((sql) => sql.includes("SET archived_at = NULL")));
  assert.ok(captured.some((sql) => sql.includes("SET is_active = false")));
  assert.ok(captured.some((sql) => sql.includes("SET is_active = true")));
});

test("classes with active students cannot be archived", async () => {
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("FROM public.students")) return { rows: [{ id: "20000000-0000-4000-8000-000000000051" }] };
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/academic-records/classes/20000000-0000-4000-8000-000000000041`,
    {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ archived: true }),
    },
  );
  assert.equal(response.status, 409);
});

test("archived academic years block term reactivation", async () => {
  let writes = 0;
  let parentRowLocked = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("FROM public.terms t")) {
        parentRowLocked = sql.includes("FOR UPDATE OF ay");
        return { rows: [{ academic_year_active: false }] };
      }
      if (sql.startsWith("UPDATE public.") || sql.includes("INSERT INTO public.audit_events")) writes += 1;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/academic-records/terms/20000000-0000-4000-8000-000000000011`,
    {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ archived: false }),
    },
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json() as { code: string }).code, "PARENT_ACADEMIC_YEAR_ARCHIVED");
  assert.equal(writes, 0);
  assert.equal(parentRowLocked, true);
});

test("archived academic years block class reactivation", async () => {
  let writes = 0;
  let parentRowLocked = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("FROM public.school_classes sc")) {
        parentRowLocked = sql.includes("FOR UPDATE OF ay");
        return { rows: [{ academic_year_active: false }] };
      }
      if (sql.startsWith("UPDATE public.") || sql.includes("INSERT INTO public.audit_events")) writes += 1;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/academic-records/classes/20000000-0000-4000-8000-000000000012`,
    {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ archived: false }),
    },
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json() as { code: string }).code, "PARENT_ACADEMIC_YEAR_ARCHIVED");
  assert.equal(writes, 0);
  assert.equal(parentRowLocked, true);
});

test("academic-year archival locks its parent row before checking active children", async () => {
  const queryOrder: string[] = [];
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("SELECT id FROM public.academic_years")) {
        queryOrder.push("lock-year");
        return { rows: [{ id: "20000000-0000-4000-8000-000000000001" }] };
      }
      if (sql.includes("SELECT count(*) FROM public.terms")) {
        queryOrder.push("check-children");
        return { rows: [{ active_children: 1 }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/academic-records/academic-years/20000000-0000-4000-8000-000000000001`,
    {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ archived: true }),
    },
  );
  assert.equal(response.status, 409);
  assert.deepEqual(queryOrder, ["lock-year", "check-children"]);
});

test("non-administrators cannot archive academic records", async () => {
  let writes = 0;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (/^(UPDATE|INSERT) public\./.test(sql)) writes += 1;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/academic-records/classes/20000000-0000-4000-8000-000000000001`,
    { method: "PATCH", headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" }, body: JSON.stringify({ archived: true }) },
  );
  assert.equal(response.status, 403);
  assert.equal(writes, 0);
});

test("academic archive endpoint rejects malformed IDs and states", async () => {
  const api = await startApi();
  const headers = { authorization: "Bearer valid-test-token", "content-type": "application/json" };
  const badId = await fetch(`${api.url}/v1/schools/nope/academic-records/classes/nope`, {
    method: "PATCH", headers, body: JSON.stringify({ archived: true }),
  });
  assert.equal(badId.status, 400);
  const badState = await fetch(`${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/academic-records/classes/20000000-0000-4000-8000-000000000001`, {
    method: "PATCH", headers, body: JSON.stringify({ archived: "yes" }),
  });
  assert.equal(badState.status, 400);
});

test("guardians cannot create academic years, terms, classes or subjects", async () => {
  let writes = 0;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (/INSERT INTO public\.(academic_years|terms|school_classes|subjects)/.test(sql)) writes += 1;
      return { rows: [] };
    },
  });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const headers = { authorization: "Bearer valid-test-token", "content-type": "application/json" };
  const requests: Array<[string, Record<string, unknown>]> = [
    [`/v1/schools/${schoolId}/academic-years`, { name: "2026/2027", startDate: "2026-09-01", endDate: "2027-07-31" }],
    [`/v1/schools/${schoolId}/terms`, { academicYearId: "20000000-0000-4000-8000-000000000001", name: "Term 1", startDate: "2026-09-01", endDate: "2026-12-15" }],
    [`/v1/schools/${schoolId}/classes`, { academicYearId: "20000000-0000-4000-8000-000000000001", name: "JHS 1" }],
    [`/v1/schools/${schoolId}/subjects`, { name: "English", code: "ENG" }],
  ];
  for (const [path, payload] of requests) {
    const response = await fetch(`${api.url}${path}`, { method: "POST", headers, body: JSON.stringify(payload) });
    assert.equal(response.status, 403, path);
  }
  assert.equal(writes, 0);
});

test("academic structure creation rejects malformed dates and identifiers before database access", async () => {
  let queried = false;
  const api = await startApi({
    query: async () => {
      queried = true;
      return { rows: [] };
    },
  });
  const headers = { authorization: "Bearer valid-test-token", "content-type": "application/json" };
  const invalidYear = await fetch(`${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/academic-years`, {
    method: "POST", headers, body: JSON.stringify({ name: "2026/2027", startDate: "2026-02-30", endDate: "2027-07-31" }),
  });
  assert.equal(invalidYear.status, 400);
  const invalidSubject = await fetch(`${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/subjects`, {
    method: "POST", headers, body: JSON.stringify({ name: "English", code: "BAD CODE" }),
  });
  assert.equal(invalidSubject.status, 400);
  const invalidSchool = await fetch(`${api.url}/v1/schools/nope/classes`, {
    method: "POST", headers, body: JSON.stringify({ academicYearId: "20000000-0000-4000-8000-000000000001", name: "JHS 1" }),
  });
  assert.equal(invalidSchool.status, 400);
  assert.equal(queried, false);
});


test("only school administrators can create teaching assignments for active staff", async () => {
  let inserted = false;
  let profileLocked = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("FROM public.staff_profiles sp")) {
        profileLocked = true;
        assert.match(sql, /FOR UPDATE OF sp/);
        return { rows: [{ employmentStatus: "active", membershipStatus: "active" }] };
      }
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("INSERT INTO public.teaching_assignments")) {
        inserted = true;
        return { rows: [{ id: "20000000-0000-4000-8000-000000000091" }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/teaching-assignments`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({
      staffUserId: "10000000-0000-4000-8000-000000000002",
      classId: "20000000-0000-4000-8000-000000000041",
      subjectId: "20000000-0000-4000-8000-000000000061",
      academicYearId: "20000000-0000-4000-8000-000000000001",
    }),
  });
  assert.equal(response.status, 201);
  assert.equal(profileLocked, true);
  assert.equal(inserted, true);
});

test("new teaching assignments are blocked for suspended employment or school access", async () => {
  let inserted = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.staff_profiles sp")) {
        return { rows: [{ employmentStatus: "suspended", membershipStatus: "active" }] };
      }
      if (sql.includes("INSERT INTO public.teaching_assignments")) inserted = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/teaching-assignments`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({
      staffUserId: "10000000-0000-4000-8000-000000000002",
      classId: "20000000-0000-4000-8000-000000000041",
      subjectId: "20000000-0000-4000-8000-000000000061",
      academicYearId: "20000000-0000-4000-8000-000000000001",
    }),
  });
  assert.equal(response.status, 409);
  assert.equal((await response.json() as { code: string }).code, "TEACHER_NOT_ACTIVE");
  assert.equal(inserted, false);
});

test("only school administrators can archive or reactivate teaching assignments", async () => {
  let updateSql = "";
  let updateValues: unknown[] = [];
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const assignmentId = "20000000-0000-4000-8000-000000000091";
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("UPDATE public.teaching_assignments")) {
        updateSql = sql;
        updateValues = values ?? [];
        return { rows: [{ id: assignmentId, status: "inactive" }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/${schoolId}/teaching-assignments/${assignmentId}`,
    {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ status: "inactive" }),
    },
  );
  assert.equal(response.status, 200);
  assert.match(updateSql, /SET assignment_status = \$3/);
  assert.match(updateSql, /WHERE school_id = \$1 AND id = \$2/);
  assert.deepEqual(updateValues, [schoolId, assignmentId, "inactive"]);
  assert.deepEqual(await response.json().then((body) => {
    const { requestId: _requestId, ...result } = body as Record<string, unknown>;
    return result;
  }), { id: assignmentId, status: "inactive" });
});

test("an assignment cannot be reactivated for a teacher with inactive employment", async () => {
  let assignmentUpdateCalled = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const assignmentId = "20000000-0000-4000-8000-000000000091";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.teaching_assignments")) {
        return { rows: [{ staffUserId: "10000000-0000-4000-8000-000000000002" }] };
      }
      if (sql.includes("FROM public.staff_profiles sp")) {
        assert.match(sql, /FOR UPDATE OF sp/);
        return { rows: [{ employmentStatus: "left", membershipStatus: "active" }] };
      }
      if (sql.startsWith("UPDATE public.teaching_assignments")) assignmentUpdateCalled = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/${schoolId}/teaching-assignments/${assignmentId}`,
    {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ status: "active" }),
    },
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json() as { code: string }).code, "TEACHER_NOT_ACTIVE");
  assert.equal(assignmentUpdateCalled, false);
});

test("non-administrators cannot change teaching assignment status", async () => {
  let updateCalled = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const assignmentId = "20000000-0000-4000-8000-000000000091";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("UPDATE public.teaching_assignments")) updateCalled = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/${schoolId}/teaching-assignments/${assignmentId}`,
    {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ status: "inactive" }),
    },
  );
  assert.equal(response.status, 403);
  assert.equal(updateCalled, false);
});

test("guardians cannot create or list teaching assignments", async () => {
  let assignmentQuery = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("public.teaching_assignments")) assignmentQuery = true;
      return { rows: [] };
    },
  });
  const headers = { authorization: "Bearer valid-test-token", "content-type": "application/json" };
  const created = await fetch(`${api.url}/v1/schools/${schoolId}/teaching-assignments`, {
    method: "POST",
    headers,
    body: JSON.stringify({
      staffUserId: "10000000-0000-4000-8000-000000000002",
      classId: "20000000-0000-4000-8000-000000000041",
      subjectId: "20000000-0000-4000-8000-000000000061",
      academicYearId: "20000000-0000-4000-8000-000000000001",
    }),
  });
  const listed = await fetch(`${api.url}/v1/schools/${schoolId}/teaching-assignments`, { headers });
  assert.equal(created.status, 403);
  assert.equal(listed.status, 403);
  assert.equal(assignmentQuery, false);
});

test("teachers can list only their own teaching assignments", async () => {
  let capturedSql = "";
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.teaching_assignments ta")) {
        capturedSql = sql;
        return { rows: [] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/teaching-assignments`, {
    headers: { authorization: "Bearer valid-test-token" },
  });
  assert.equal(response.status, 200);
  assert.match(capturedSql, /ta\.staff_user_id = \$3/);
});


test("teacher directory is limited to school administrators and active teachers", async () => {
  let directoryQuery = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.list_school_staff($1)")) {
        directoryQuery = true;
        assert.equal(sql.includes("membership_status"), true);
        assert.equal(sql.includes("employment_status"), true);
        assert.equal(sql.includes("account_active"), true);
        return { rows: [{ id: "10000000-0000-4000-8000-000000000002", displayName: "Teacher One", staffNumber: "T-001" }] };
      }
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      return { rows: [] };
    },
  });
  const response = await fetch(api.url + "/v1/schools/" + schoolId + "/teachers", {
    headers: { authorization: "Bearer valid-test-token" },
  });
  assert.equal(response.status, 200);
  assert.equal(directoryQuery, true);
  assert.deepEqual((await response.json() as { items: unknown[] }).items, [
    { id: "10000000-0000-4000-8000-000000000002", displayName: "Teacher One", staffNumber: "T-001" },
  ]);
});

test("staff directory lists school-scoped teachers and non-teaching staff with both status layers", async () => {
  let directoryQuery = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.list_school_staff($1)")) {
        directoryQuery = true;
        return { rows: [
          { id: "10000000-0000-4000-8000-000000000002", displayName: "Teacher One", role: "teacher", staffNumber: "T-001", employmentStatus: "active", membershipStatus: "active", accountActive: true },
          { id: "10000000-0000-4000-8000-000000000003", displayName: "Former Staff", role: "staff", staffNumber: "S-004", employmentStatus: "left", membershipStatus: "suspended", accountActive: false },
        ] };
      }
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      return { rows: [] };
    },
  });
  const response = await fetch(api.url + "/v1/schools/" + schoolId + "/staff", {
    headers: { authorization: "Bearer valid-test-token" },
  });
  assert.equal(response.status, 200);
  assert.equal(directoryQuery, true);
  assert.deepEqual((await response.json() as { items: unknown[] }).items, [
    { id: "10000000-0000-4000-8000-000000000002", displayName: "Teacher One", role: "teacher", staffNumber: "T-001", employmentStatus: "active", membershipStatus: "active", accountActive: true },
    { id: "10000000-0000-4000-8000-000000000003", displayName: "Former Staff", role: "staff", staffNumber: "S-004", employmentStatus: "left", membershipStatus: "suspended", accountActive: false },
  ]);
});

test("school administrators change staff employment status and audit the same transaction", async () => {
  let updateSql = "";
  let auditSql = "";
  let updateValues: unknown[] = [];
  let auditValues: unknown[] = [];
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const staffUserId = "10000000-0000-4000-8000-000000000002";
  const profileId = "30000000-0000-4000-8000-000000000003";
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.staff_profiles sp")) {
        assert.match(sql, /FOR UPDATE OF sp/);
        return { rows: [{ staffProfileId: profileId, employmentStatus: "active", role: "teacher" }] };
      }
      if (sql.includes("FROM public.teaching_assignments")) return { rows: [{ count: 0 }] };
      if (sql.startsWith("UPDATE public.staff_profiles")) {
        updateSql = sql;
        updateValues = values ?? [];
        return { rows: [{ staffProfileId: profileId, employmentStatus: "suspended" }] };
      }
      if (sql.includes("INSERT INTO public.audit_events")) {
        auditSql = sql;
        auditValues = values ?? [];
        return { rows: [] };
      }
      throw new Error("Unexpected query: " + sql);
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/staff/${staffUserId}/employment-status`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ status: "suspended" }),
  });
  assert.equal(response.status, 200);
  const body = await response.json() as Record<string, unknown>;
  assert.equal(body.employmentStatus, "suspended");
  assert.equal(body.previousStatus, "active");
  assert.equal(body.changed, true);
  assert.match(updateSql, /SET employment_status = \$3/);
  assert.deepEqual(updateValues, [schoolId, staffUserId, "suspended"]);
  assert.match(auditSql, /staff_employment_status_changed/);
  assert.match(auditSql, /staff_profile/);
  assert.equal(auditValues[0], schoolId);
  assert.equal(auditValues[2], profileId);
  assert.deepEqual(JSON.parse(String(auditValues[3])), {
    role: "teacher",
    previousStatus: "active",
    newStatus: "suspended",
  });
});

test("teachers with active class assignments cannot be suspended or marked as left", async () => {
  let updated = false;
  let audited = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const staffUserId = "10000000-0000-4000-8000-000000000002";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.staff_profiles sp")) {
        return { rows: [{ staffProfileId: "30000000-0000-4000-8000-000000000003", employmentStatus: "active", role: "teacher" }] };
      }
      if (sql.includes("FROM public.teaching_assignments")) return { rows: [{ count: 2 }] };
      if (sql.startsWith("UPDATE public.staff_profiles")) updated = true;
      if (sql.includes("INSERT INTO public.audit_events")) audited = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/staff/${staffUserId}/employment-status`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ status: "left" }),
  });
  assert.equal(response.status, 409);
  assert.equal((await response.json() as { code: string }).code, "ACTIVE_TEACHING_ASSIGNMENTS");
  assert.equal(updated, false);
  assert.equal(audited, false);
});

test("non-administrators cannot change staff employment status", async () => {
  let staffRead = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const staffUserId = "10000000-0000-4000-8000-000000000002";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.staff_profiles sp")) staffRead = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/staff/${staffUserId}/employment-status`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ status: "suspended" }),
  });
  assert.equal(response.status, 403);
  assert.equal(staffRead, false);
});

test("staff employment status endpoint rejects unsupported states and extra fields", async () => {
  let queried = false;
  const api = await startApi({ query: async () => { queried = true; return { rows: [] }; } });
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const staffUserId = "10000000-0000-4000-8000-000000000002";
  for (const body of [
    { status: "revoked" },
    { status: "suspended", role: "school_admin" },
  ]) {
    const response = await fetch(`${api.url}/v1/schools/${schoolId}/staff/${staffUserId}/employment-status`, {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify(body),
    });
    assert.equal(response.status, 400);
  }
  assert.equal(queried, false);
});

test("unchanged staff employment status does not create a duplicate audit event", async () => {
  let updated = false;
  let audited = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const staffUserId = "10000000-0000-4000-8000-000000000002";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.staff_profiles sp")) {
        return { rows: [{ staffProfileId: "30000000-0000-4000-8000-000000000003", employmentStatus: "active", role: "teacher" }] };
      }
      if (sql.startsWith("UPDATE public.staff_profiles")) updated = true;
      if (sql.includes("INSERT INTO public.audit_events")) audited = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/staff/${staffUserId}/employment-status`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ status: "active" }),
  });
  assert.equal(response.status, 200);
  assert.equal((await response.json() as Record<string, unknown>).changed, false);
  assert.equal(updated, false);
  assert.equal(audited, false);
});

test("non-administrators cannot load the staff directory", async () => {
  let directoryQuery = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.school_memberships sm")) directoryQuery = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/staff`, {
    headers: { authorization: "Bearer valid-test-token" },
  });
  assert.equal(response.status, 403);
  assert.equal(directoryQuery, false);
});

test("invalid school IDs are rejected before staff directory access", async () => {
  let queried = false;
  const api = await startApi({ query: async () => { queried = true; return { rows: [] }; } });
  const response = await fetch(`${api.url}/v1/schools/not-a-uuid/staff`, {
    headers: { authorization: "Bearer valid-test-token" },
  });
  assert.equal(response.status, 400);
  assert.equal(queried, false);
});

test("guardian directory returns only the school-scoped active guardian accounts", async () => {
  let directoryCalled = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({ query: async (sql) => {
    if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
    if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
    if (sql.includes("public.list_school_guardians")) {
      directoryCalled = true;
      assert.match(sql, /ORDER BY display_name, user_id/);
      return { rows: [
        { id: "10000000-0000-4000-8000-000000000021", displayName: "Guardian One" },
        { id: "10000000-0000-4000-8000-000000000022", displayName: "Guardian Two" },
      ] };
    }
    return { rows: [] };
  }});
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/guardians/directory`, { headers: { authorization: "Bearer valid-test-token" } });
  assert.equal(response.status, 200);
  assert.equal(directoryCalled, true);
  assert.deepEqual((await response.json() as { items: unknown[] }).items, [
    { id: "10000000-0000-4000-8000-000000000021", displayName: "Guardian One" },
    { id: "10000000-0000-4000-8000-000000000022", displayName: "Guardian Two" },
  ]);
});

test("non-administrators cannot load the guardian directory", async () => {
  let directoryCalled = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({ query: async (sql) => {
    if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
    if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
    if (sql.includes("public.list_school_guardians")) directoryCalled = true;
    return { rows: [] };
  }});
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/guardians/directory`, { headers: { authorization: "Bearer valid-test-token" } });
  assert.equal(response.status, 403);
  assert.equal(directoryCalled, false);
});

test("invalid school IDs are rejected before guardian directory access", async () => {
  let queried = false;
  const api = await startApi({ query: async () => { queried = true; return { rows: [] }; } });
  const response = await fetch(`${api.url}/v1/schools/not-a-uuid/guardians/directory`, { headers: { authorization: "Bearer valid-test-token" } });
  assert.equal(response.status, 400);
  assert.equal(queried, false);
});

test("teachers and guardians cannot load the administrator teacher directory", async () => {
  let directoryQuery = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.school_memberships sm")) directoryQuery = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/teachers`, {
    headers: { authorization: "Bearer valid-test-token" },
  });
  assert.equal(response.status, 403);
  assert.equal(directoryQuery, false);
});


test("authenticated guardian can submit a private child-link request without student lookup", async () => {
  let requestInsert = false;
  let requestValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.guardian_link_requests")) {
        requestInsert = true;
        requestValues = values ?? [];
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/guardians/link-requests`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ admissionNumber: "LOJ-001", learnerName: "Ama Mensah" }),
    },
  );
  const responseBody = await response.clone().text();
  assert.equal(response.status, 201, responseBody);
  const body = JSON.parse(responseBody) as Record<string, unknown>;
  assert.match(String(body.message), /Child records remain hidden/);
  assert.equal("studentId" in body, false);
  assert.equal(requestInsert, true);
  assert.deepEqual(requestValues, [
    "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000001",
    "LOJ-001",
    "Ama Mensah",
  ]);
});

test("non-guardian cannot submit a child-link request", async () => {
  let attemptedInsert = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.guardian_link_requests")) attemptedInsert = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/guardians/link-requests`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ admissionNumber: "LOJ-001", learnerName: "Ama Mensah" }),
    },
  );
  assert.equal(response.status, 403);
  assert.equal(attemptedInsert, false);
});

test("only school administrators can approve parent child-link requests", async () => {
  let attemptedDecision = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("WITH decided AS")) attemptedDecision = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/guardians/link-requests/20000000-0000-4000-8000-000000000001`,
    {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ decision: "verified" }),
    },
  );
  assert.equal(response.status, 403);
  assert.equal(attemptedDecision, false);
});

test("guardian can send a school contact request without exposing staff contact details", async () => {
  let insertValues: unknown[] = [];
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "guardian" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.guardian_contact_requests")) {
        insertValues = values ?? [];
        return { rows: [{ requestId: "20000000-0000-4000-8000-000000000001", status: "open" }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/contact-requests`,
    {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ subject: "School fees", message: "Please explain the balance." }),
    },
  );
  assert.equal(response.status, 201);
  assert.deepEqual(insertValues, [
    "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000001",
    null,
    "School fees",
    "Please explain the balance.",
  ]);
});

test("only school administrators can reply to parent contact requests", async () => {
  let updateAttempted = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("UPDATE public.guardian_contact_requests")) updateAttempted = true;
      return { rows: [] };
    },
  });
  const response = await fetch(
    `${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/contact-requests/20000000-0000-4000-8000-000000000001`,
    {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ staffReply: "Visit the office.", status: "responded" }),
    },
  );
  assert.equal(response.status, 403);
  assert.equal(updateAttempted, false);
});


test("only school administrators can register students in their school", async () => {
  let insertedValues: unknown[] | undefined;
  let enrollmentValues: unknown[] | undefined;
  let enrollmentSql: string | undefined;
  let auditValues: unknown[] | undefined;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.school_classes sc")) return { rows: [{ id: "20000000-0000-4000-8000-000000000041" }] };
      if (sql.includes("INSERT INTO public.student_class_enrollments")) {
        enrollmentSql = sql;
        enrollmentValues = values;
        return { rows: [{ id: "20000000-0000-4000-8000-000000000061" }] };
      }
      if (sql.includes("INSERT INTO public.audit_events")) {
        auditValues = values;
        return { rows: [] };
      }
      if (sql.includes("INSERT INTO public.students")) {
        insertedValues = values;
        return { rows: [{
          id: "20000000-0000-4000-8000-000000000051",
          schoolId,
          admissionNumber: "LOJ-2027-001",
          displayName: "Synthetic Learner",
          classId: "20000000-0000-4000-8000-000000000041",
          studentStatus: "active",
        }] };
      }
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/students`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({
      admissionNumber: " LOJ-2027-001 ",
      displayName: " Synthetic Learner ",
      classId: "20000000-0000-4000-8000-000000000041",
    }),
  });
  assert.equal(response.status, 201);
  assert.deepEqual(insertedValues, [schoolId, "LOJ-2027-001", "Synthetic Learner", "20000000-0000-4000-8000-000000000041"]);
  assert.ok(enrollmentSql?.includes("CURRENT_DATE"));
  assert.deepEqual(enrollmentValues, [
    schoolId,
    "20000000-0000-4000-8000-000000000051",
    "20000000-0000-4000-8000-000000000041",
  ]);
  assert.deepEqual(auditValues, [
    schoolId,
    schoolId,
    "20000000-0000-4000-8000-000000000051",
    JSON.stringify({ classAssigned: true }),
  ]);
  const body = await response.json() as { admissionNumber: string; displayName: string; schoolId: string };
  assert.equal(body.admissionNumber, "LOJ-2027-001");
  assert.equal(body.displayName, "Synthetic Learner");
  assert.equal(body.schoolId, schoolId);
});

test("admitting a student without a class does not create a class enrollment", async () => {
  let enrollmentWrite = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("INSERT INTO public.students")) return { rows: [{
        id: "20000000-0000-4000-8000-000000000052",
        schoolId,
        admissionNumber: "LOJ-UNASSIGNED-001",
        displayName: "Synthetic Unassigned Learner",
        classId: null,
        studentStatus: "active",
      }] };
      if (sql.includes("INSERT INTO public.student_class_enrollments")) enrollmentWrite = true;
      if (sql.includes("INSERT INTO public.audit_events")) return { rows: [] };
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/students`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({
      admissionNumber: "LOJ-UNASSIGNED-001",
      displayName: "Synthetic Unassigned Learner",
    }),
  });
  assert.equal(response.status, 201);
  assert.equal(enrollmentWrite, false);
});

test("student admission retries return the original record without creating a duplicate", async () => {
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const operationId = "40000000-0000-4000-8000-000000000001";
  const student = {
    id: "20000000-0000-4000-8000-000000000051",
    schoolId,
    admissionNumber: "LOJ-OFFLINE-001",
    displayName: "Synthetic Offline Learner",
    classId: null,
    studentStatus: "active",
  };
  let savedReceipt: { payloadHash: string; outcome: { student: typeof student } } | undefined;
  let studentWrites = 0;
  let receiptWrites = 0;
  const api = await startApi({
    query: async (sql, values = []) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("pg_advisory_xact_lock")) return { rows: [] };
      if (sql.includes("FROM public.sync_operation_receipts")) {
        return {
          rows: savedReceipt ? [{
            schoolId,
            actorUserId: "10000000-0000-4000-8000-000000000001",
            operationType: "student.admission",
            payloadHash: savedReceipt.payloadHash,
            outcomeStatus: "accepted",
            outcome: savedReceipt.outcome,
          }] : [],
        };
      }
      if (sql.includes("INSERT INTO public.students")) {
        studentWrites += 1;
        return { rows: [student] };
      }
      if (sql.includes("INSERT INTO public.audit_events")) return { rows: [] };
      if (sql.includes("INSERT INTO public.sync_operation_receipts")) {
        receiptWrites += 1;
        savedReceipt = {
          payloadHash: String(values[3]),
          outcome: JSON.parse(String(values[4])) as { student: typeof student },
        };
        return { rows: [] };
      }
      return { rows: [] };
    },
  });
  const submit = (displayName: string) => fetch(`${api.url}/v1/schools/${schoolId}/students`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({
      operationId,
      admissionNumber: "LOJ-OFFLINE-001",
      displayName,
    }),
  });

  const first = await submit("Synthetic Offline Learner");
  assert.equal(first.status, 201);
  assert.equal((await first.json() as { id: string }).id, student.id);

  const retry = await submit("Synthetic Offline Learner");
  assert.equal(retry.status, 200);
  assert.equal((await retry.json() as { id: string }).id, student.id);
  assert.equal(studentWrites, 1);
  assert.equal(receiptWrites, 1);

  const changedPayload = await submit("Different Synthetic Learner");
  assert.equal(changedPayload.status, 409);
  assert.equal((await changedPayload.json() as { code: string }).code, "STUDENT_ADMISSION_OPERATION_CONFLICT");
  assert.equal(studentWrites, 1);
});

test("student admission rejects an inactive or archived class before creating a record", async () => {
  let studentWrite = false;
  let auditWrite = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FROM public.school_classes sc")) return { rows: [] };
      if (sql.includes("INSERT INTO public.students")) studentWrite = true;
      if (sql.includes("INSERT INTO public.audit_events")) auditWrite = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/students`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({
      admissionNumber: "LOJ-2027-002",
      displayName: "Synthetic Learner",
      classId: "20000000-0000-4000-8000-000000000041",
    }),
  });
  assert.equal(response.status, 409);
  assert.equal((await response.json() as { code: string }).code, "STUDENT_CLASS_NOT_ACTIVE");
  assert.equal(studentWrite, false);
  assert.equal(auditWrite, false);
});

test("teachers and guardians cannot register students", async () => {
  let studentWrite = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  for (const role of ["teacher", "guardian"]) {
    const api = await startApi({
      query: async (sql) => {
        if (sql.includes("public.school_memberships")) return { rows: [{ role }] };
        if (sql.includes("INSERT INTO public.students")) studentWrite = true;
        return { rows: [] };
      },
    });
    const response = await fetch(`${api.url}/v1/schools/${schoolId}/students`, {
      method: "POST",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify({ admissionNumber: "LOJ-001", displayName: "Synthetic Learner" }),
    });
    assert.equal(response.status, 403);
  }
  assert.equal(studentWrite, false);
});

test("student admission validates fields before database access", async () => {
  let queried = false;
  const api = await startApi({
    query: async () => {
      queried = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/students`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ admissionNumber: " ", displayName: "Synthetic Learner", classId: "bad-id" }),
  });
  assert.equal(response.status, 400);
  assert.equal(queried, false);
});

test("student admission conflicts return a safe conflict response", async () => {
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("public.schools")) return { rows: [{ id: "10000000-0000-4000-8000-000000000001" }] };
      if (sql.includes("INSERT INTO public.students")) throw Object.assign(new Error("duplicate"), { code: "23505" });
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/10000000-0000-4000-8000-000000000001/students`, {
    method: "POST",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ admissionNumber: "LOJ-001", displayName: "Synthetic Learner" }),
  });
  assert.equal(response.status, 409);
  assert.equal((await response.json() as { code: string }).code, "STUDENT_ADMISSION_CONFLICT");
});

test("school admin can suspend a school member with an audit event", async () => {
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const memberUserId = "20000000-0000-4000-8000-000000000002";
  const membershipId = "30000000-0000-4000-8000-000000000003";
  let updated = false;
  let auditValues: unknown[] | undefined;
  const api = await startApi({
    query: async (sql, values) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FOR UPDATE")) return { rows: [{ membershipId, role: "teacher", status: "active" }] };
      if (sql.includes("pg_advisory_xact_lock")) return { rows: [] };
      if (sql.startsWith("UPDATE public.school_memberships")) {
        updated = true;
        assert.deepEqual(values, [schoolId, memberUserId, "suspended"]);
        return { rows: [{ membershipId, status: "suspended" }] };
      }
      if (sql.includes("INSERT INTO public.audit_events")) {
        auditValues = values;
        return { rows: [] };
      }
      throw new Error("Unexpected query: " + sql);
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/members/${memberUserId}`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ status: "suspended" }),
  });
  assert.equal(response.status, 200);
  const body = await response.json() as Record<string, unknown>;
  delete body.requestId;
  assert.deepEqual(body, {
    memberUserId, membershipId, status: "suspended",
    previousStatus: "active", changed: true,
  });
  assert.equal(updated, true);
  assert.deepEqual(auditValues, [
    schoolId,
    "10000000-0000-4000-8000-000000000001",
    membershipId,
    JSON.stringify({ role: "teacher", previousStatus: "active", newStatus: "suspended" }),
  ]);
});

test("non-admin school members cannot suspend another member", async () => {
  let attemptedMutation = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const memberUserId = "20000000-0000-4000-8000-000000000002";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("UPDATE public.school_memberships") || sql.includes("INSERT INTO public.audit_events")) attemptedMutation = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/members/${memberUserId}`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ status: "suspended" }),
  });
  assert.equal(response.status, 403);
  assert.equal(attemptedMutation, false);
});

test("a school admin cannot suspend their own membership", async () => {
  let targetLookup = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const ownUserId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FOR UPDATE")) targetLookup = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/members/${ownUserId}`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ status: "suspended" }),
  });
  assert.equal(response.status, 409);
  assert.equal((await response.json() as { code: string }).code, "SELF_MEMBERSHIP_CHANGE_DENIED");
  assert.equal(targetLookup, false);
});

test("the last active school administrator cannot be suspended", async () => {
  let updated = false;
  let audited = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const memberUserId = "20000000-0000-4000-8000-000000000002";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FOR UPDATE")) return { rows: [{ membershipId: "30000000-0000-4000-8000-000000000003", role: "school_admin", status: "active" }] };
      if (sql.includes("active_school_admin_count")) return { rows: [{ count: 1 }] };
      if (sql.startsWith("UPDATE public.school_memberships")) updated = true;
      if (sql.includes("INSERT INTO public.audit_events")) audited = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/members/${memberUserId}`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ status: "revoked" }),
  });
  assert.equal(response.status, 409);
  assert.equal((await response.json() as { code: string }).code, "LAST_ACTIVE_SCHOOL_ADMIN");
  assert.equal(updated, false);
  assert.equal(audited, false);
});

test("school member status endpoint refuses reactivation and unexpected fields", async () => {
  let queried = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const memberUserId = "20000000-0000-4000-8000-000000000002";
  const api = await startApi({ query: async () => { queried = true; return { rows: [] }; } });
  for (const body of [
    { status: "active" },
    { status: "suspended", role: "school_admin" },
  ]) {
    const response = await fetch(`${api.url}/v1/schools/${schoolId}/members/${memberUserId}`, {
      method: "PATCH",
      headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
      body: JSON.stringify(body),
    });
    assert.equal(response.status, 400);
  }
  assert.equal(queried, false);
});

test("a revoked membership cannot be changed again", async () => {
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const memberUserId = "20000000-0000-4000-8000-000000000002";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("FOR UPDATE")) return { rows: [{ membershipId: "30000000-0000-4000-8000-000000000003", role: "teacher", status: "revoked" }] };
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/members/${memberUserId}`, {
    method: "PATCH",
    headers: { authorization: "Bearer valid-test-token", "content-type": "application/json" },
    body: JSON.stringify({ status: "suspended" }),
  });
  assert.equal(response.status, 409);
  assert.equal((await response.json() as { code: string }).code, "SCHOOL_MEMBER_ALREADY_REVOKED");
});

test("only school administrators can list school membership status", async () => {
  const schoolId = "10000000-0000-4000-8000-000000000001";
  let memberListQueried = false;
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "school_admin" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("public.list_school_members")) {
        memberListQueried = true;
        return { rows: [{ id: "20000000-0000-4000-8000-000000000002", displayName: "Synthetic Teacher", role: "teacher", status: "active", accountActive: true }] };
      }
      throw new Error("Unexpected query: " + sql);
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/members`, {
    headers: { authorization: "Bearer valid-test-token" },
  });
  assert.equal(response.status, 200);
  const body = await response.json() as { items: Record<string, unknown>[] };
  assert.equal(memberListQueried, true);
  assert.deepEqual(body.items, [{
    id: "20000000-0000-4000-8000-000000000002",
    displayName: "Synthetic Teacher",
    role: "teacher",
    status: "active",
    accountActive: true,
  }]);
  assert.equal("phone" in body.items[0]!, false);
  assert.equal("email" in body.items[0]!, false);
});

test("teachers cannot list school member status", async () => {
  let memberListQueried = false;
  const schoolId = "10000000-0000-4000-8000-000000000001";
  const api = await startApi({
    query: async (sql) => {
      if (sql.includes("SELECT role FROM public.school_memberships")) return { rows: [{ role: "teacher" }] };
      if (sql.includes("SELECT 1 FROM public.schools")) return { rows: [{ id: schoolId }] };
      if (sql.includes("public.list_school_members")) memberListQueried = true;
      return { rows: [] };
    },
  });
  const response = await fetch(`${api.url}/v1/schools/${schoolId}/members`, {
    headers: { authorization: "Bearer valid-test-token" },
  });
  assert.equal(response.status, 403);
  assert.equal(memberListQueried, false);
});
