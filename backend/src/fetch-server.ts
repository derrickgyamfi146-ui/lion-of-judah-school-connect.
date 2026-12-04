import { randomUUID } from "node:crypto";
import type { IncomingHttpHeaders } from "node:http";

import { AuthenticatedRequestRateLimiter } from "./request-rate-limiter.js";
import { AttendanceInputError } from "./attendance-sync.js";
import { AuthenticationError, type Authenticator } from "./auth.js";
import {
  FeeBalanceExceededError,
  FeePaymentConflictError,
  FeePaymentInputError,
} from "./fee-payments.js";
import { FeePaymentReversalInputError } from "./fee-payment-reversals.js";
import { FeeInvoiceInputError } from "./fee-invoices.js";
import { UnknownAccountError, type UserDatabase } from "./database.js";
import { ApiError, route } from "./server.js";
import { requireAdminActivationPepper } from "./admin-activation-code.js";

export interface ApiFetchDependencies {
  authenticator: Authenticator;
  database: UserDatabase;
  adminActivationPepper: string;
  readiness?: () => Promise<boolean>;
  rateLimitMaxRequests?: number;
  rateLimitWindowMs?: number;
  guardianLinkRequestRateLimitMaxRequests?: number;
  guardianLinkRequestRateLimitWindowMs?: number;
  adminActivationCodeRateLimitMaxRequests?: number;
  adminActivationCodeRateLimitWindowMs?: number;
}

const BODY_LIMIT_BYTES = 262_144;

function jsonResponse(
  status: number,
  body: Record<string, unknown>,
  requestId: string,
  additionalHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify({ ...body, requestId }), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
      "x-content-type-options": "nosniff",
      "x-frame-options": "DENY",
      "referrer-policy": "no-referrer",
      "content-security-policy": "default-src 'none'; frame-ancestors 'none'; base-uri 'none'",
      "x-request-id": requestId,
      ...additionalHeaders,
    },
  });
}

async function readJsonBody(request: Request): Promise<unknown> {
  const contentType = request.headers.get("content-type");
  if (!contentType || !contentType.toLowerCase().includes("application/json")) {
    throw new ApiError(415, "JSON_REQUIRED", "Send the request body as JSON.");
  }

  const reader = request.body?.getReader();
  if (!reader) {
    throw new ApiError(400, "INVALID_JSON", "The request body is not valid JSON.");
  }

  const decoder = new TextDecoder();
  let body = "";
  let totalBytes = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      totalBytes += value.byteLength;
      if (totalBytes > BODY_LIMIT_BYTES) {
        await reader.cancel();
        throw new ApiError(413, "BODY_TOO_LARGE", "The request body is too large.");
      }
      body += decoder.decode(value, { stream: true });
    }
    body += decoder.decode();
    return JSON.parse(body) as unknown;
  } catch (error) {
    if (error instanceof ApiError) throw error;
    throw new ApiError(400, "INVALID_JSON", "The request body is not valid JSON.");
  } finally {
    reader.releaseLock();
  }
}

function requiresJsonBody(method: string, pathname: string): boolean {
  if (method !== "POST" && method !== "PATCH") return false;
  return (
    /^\/v1\/schools\/[^/]+\/attendance\/sync$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/fees\/payments\/sync$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/fees\/payments\/[^/]+\/reversals$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/fees\/invoices$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/announcements$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/homework$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/results$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/results\/[^/]+$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/(academic-years|terms|classes|subjects)$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/academic-records\/(academic-years|terms|classes|subjects)\/[^/]+$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/teaching-assignments$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/teaching-assignments\/[^/]+$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/staff\/[^/]+\/employment-status$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/members\/[^/]+$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/guardians\/links$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/guardians\/links\/[^/]+$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/guardians\/link-requests$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/guardians\/link-requests\/[^/]+$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/contact-requests$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/contact-requests\/[^/]+$/.test(pathname) ||
    pathname === "/v1/admin/activation/redeem" ||
    pathname === "/v1/member-invitations/redeem" ||
    /^\/v1\/schools\/[^/]+\/member-invitations$/.test(pathname) ||
    /^\/v1\/schools\/[^/]+\/member-invitations\/[^/]+$/.test(pathname) ||
    (method === "POST" && /^\/v1\/schools\/[^/]+\/students$/.test(pathname))
  );
}

/**
 * Web-standard HTTP adapter for Neon Functions and other fetch-based hosts.
 * It delegates school authorization and every domain endpoint to the same
 * route() implementation used by the existing Node server.
 */
export function createApiFetchHandler(dependencies: ApiFetchDependencies) {
  requireAdminActivationPepper(dependencies.adminActivationPepper);
  const rateLimiter = new AuthenticatedRequestRateLimiter(
    dependencies.rateLimitMaxRequests ?? 600,
    dependencies.rateLimitWindowMs ?? 60_000,
  );
  const guardianLinkRequestRateLimiter = new AuthenticatedRequestRateLimiter(
    dependencies.guardianLinkRequestRateLimitMaxRequests ?? 10,
    dependencies.guardianLinkRequestRateLimitWindowMs ?? 60_000,
  );
  const adminActivationCodeRateLimiter = new AuthenticatedRequestRateLimiter(
    dependencies.adminActivationCodeRateLimitMaxRequests ?? 5,
    dependencies.adminActivationCodeRateLimitWindowMs ?? 15 * 60_000,
  );
  const memberInvitationRateLimiter = new AuthenticatedRequestRateLimiter(8, 15 * 60_000);

  return async function fetchSchoolApi(request: Request): Promise<Response> {
    const requestId = randomUUID();
    try {
      const url = new URL(request.url);
      if (request.method === "GET" && url.pathname === "/health") {
        return jsonResponse(200, { status: "ok" }, requestId);
      }
      if (request.method === "GET" && url.pathname === "/ready") {
        const ready = await (dependencies.readiness?.() ?? Promise.resolve(true));
        return jsonResponse(
          ready ? 200 : 503,
          { status: ready ? "ready" : "not_ready" },
          requestId,
        );
      }

      const authHeaders: IncomingHttpHeaders = {};
      request.headers.forEach((value, key) => {
        authHeaders[key.toLowerCase()] = value;
      });
      const identitySubject = await dependencies.authenticator.authenticate(authHeaders);

      const rateLimit = rateLimiter.consume(identitySubject);
      if (!rateLimit.allowed) {
        return jsonResponse(
          429,
          {
            code: "RATE_LIMITED",
            message: "Too many requests. Wait briefly and try again.",
          },
          requestId,
          { "retry-after": String(rateLimit.retryAfterSeconds) },
        );
      }

      if (request.method === "POST" && url.pathname === "/v1/admin/activation/redeem") {
        const activationLimit = adminActivationCodeRateLimiter.consume(identitySubject);
        if (!activationLimit.allowed) {
          return jsonResponse(
            429,
            {
              code: "ADMIN_ACTIVATION_RATE_LIMITED",
              message: "Too many activation attempts. Wait before trying again.",
            },
            requestId,
            { "retry-after": String(activationLimit.retryAfterSeconds) },
          );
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
          return jsonResponse(
            429,
            {
              code: "MEMBER_INVITATION_RATE_LIMITED",
              message: "Too many invitation attempts. Wait before trying again.",
            },
            requestId,
            { "retry-after": String(invitationLimit.retryAfterSeconds) },
          );
        }
      }

      if (
        request.method === "POST" &&
        /^\/v1\/schools\/[^/]+\/guardians\/link-requests$/.test(url.pathname)
      ) {
        const guardianLimit = guardianLinkRequestRateLimiter.consume(identitySubject);
        if (!guardianLimit.allowed) {
          return jsonResponse(
            429,
            {
              code: "GUARDIAN_LINK_REQUEST_RATE_LIMITED",
              message: "Too many child-link requests. Wait briefly before sending another.",
            },
            requestId,
            { "retry-after": String(guardianLimit.retryAfterSeconds) },
          );
        }
      }

      const requestBody = requiresJsonBody(request.method, url.pathname)
        ? await readJsonBody(request)
        : undefined;
      const result = await route(
        request.method,
        url,
        identitySubject,
        dependencies.database,
        dependencies.adminActivationPepper,
        requestBody,
      );
      return jsonResponse(result.status, result.body, requestId);
    } catch (error) {
      if (error instanceof FeeInvoiceInputError) {
        return jsonResponse(400, { code: "INVALID_FEE_INVOICE", message: error.message }, requestId);
      }
      if (error instanceof FeePaymentInputError) {
        return jsonResponse(400, { code: "INVALID_FEE_PAYMENT", message: error.message }, requestId);
      }
      if (error instanceof FeePaymentReversalInputError) {
        return jsonResponse(400, { code: "INVALID_FEE_PAYMENT_REVERSAL", message: error.message }, requestId);
      }
      if (error instanceof FeeBalanceExceededError) {
        return jsonResponse(409, { code: "FEE_BALANCE_EXCEEDED", message: error.message }, requestId);
      }
      if (error instanceof FeePaymentConflictError) {
        return jsonResponse(409, { code: "FEE_PAYMENT_CONFLICT", message: error.message }, requestId);
      }
      if (error instanceof AttendanceInputError) {
        return jsonResponse(400, { code: "INVALID_ATTENDANCE_REQUEST", message: error.message }, requestId);
      }
      if (error instanceof AuthenticationError) {
        return jsonResponse(401, { code: "UNAUTHORIZED", message: error.message }, requestId);
      }
      if (error instanceof UnknownAccountError) {
        return jsonResponse(403, { code: "ACCOUNT_NOT_REGISTERED", message: error.message }, requestId);
      }
      if (error instanceof ApiError) {
        return jsonResponse(error.status, { code: error.code, message: error.message }, requestId);
      }
      return jsonResponse(
        500,
        {
          code: "INTERNAL_ERROR",
          message: "The request could not be completed. Provide the request ID to the school support team.",
        },
        requestId,
      );
    }
  };
}
