import test from "node:test";
import assert from "node:assert/strict";

import { AuthenticationError, type Authenticator } from "./auth.js";
import type { Queryable, UserDatabase } from "./database.js";
import { createApiFetchHandler } from "./fetch-server.js";

function dependencies(overrides: {
  authenticate?: Authenticator["authenticate"];
  withUser?: UserDatabase["withUser"];
  withIdentity?: UserDatabase["withIdentity"];
  readiness?: () => Promise<boolean>;
} = {}) {
  const authenticator: Authenticator = {
    authenticate: overrides.authenticate ?? (async () => "firebase-user-123"),
  };
  const database: UserDatabase = {
    withUser: overrides.withUser ?? (async <T>(
      _identitySubject: string,
      work: (db: Queryable, userId: string) => Promise<T>,
    ) => work(
      { query: async () => ({ rows: [] }) },
      "00000000-0000-4000-8000-000000000001",
    )),
    withIdentity: overrides.withIdentity ?? (async <T>(
      work: (db: Queryable) => Promise<T>,
    ) => work({ query: async () => ({ rows: [] }) })),
  };
  return {
    authenticator,
    database,
    adminActivationPepper: "fetch-adapter-test-admin-activation-pepper-32-bytes",
    readiness: overrides.readiness ?? (async () => true),
  };
}

test("GET /health returns a no-store health response without authenticating", async () => {
  const handler = createApiFetchHandler(dependencies({
    authenticate: async () => {
      throw new Error("Health must not require authentication");
    },
  }));

  const response = await handler(new Request("https://school.example/health"));
  const body = await response.json() as Record<string, unknown>;

  assert.equal(response.status, 200);
  assert.equal(body.status, "ok");
  assert.equal(response.headers.get("cache-control"), "no-store");
  assert.ok(response.headers.get("x-request-id"));
});

test("GET /ready returns 503 when the database readiness check fails", async () => {
  const handler = createApiFetchHandler(dependencies({
    authenticate: async () => {
      throw new Error("Readiness must not require authentication");
    },
    readiness: async () => false,
  }));

  const response = await handler(new Request("https://school.example/ready"));
  const body = await response.json() as Record<string, unknown>;

  assert.equal(response.status, 503);
  assert.equal(body.status, "not_ready");
});

test("protected routes reject missing or invalid bearer authentication", async () => {
  const handler = createApiFetchHandler(dependencies({
    authenticate: async () => {
      throw new AuthenticationError("A bearer token is required.");
    },
  }));

  const response = await handler(new Request("https://school.example/v1/me"));
  const body = await response.json() as Record<string, unknown>;

  assert.equal(response.status, 401);
  assert.equal(body.code, "UNAUTHORIZED");
  assert.equal(typeof body.requestId, "string");
});

test("GET /v1/me uses the shared school API route and validated identity", async () => {
  let receivedIdentity = "";
  const handler = createApiFetchHandler(dependencies({
    withUser: async <T>(
      identitySubject: string,
      work: (db: Queryable, userId: string) => Promise<T>,
    ) => {
      receivedIdentity = identitySubject;
      const db: Queryable = {
        query: async () => ({
          rows: [{
            account_context: {
              user: {
                id: "00000000-0000-4000-8000-000000000001",
                display_name: "Approved School Administrator",
                account_active: true,
              },
              memberships: [],
            },
          }],
        }),
      };
      return work(db, "00000000-0000-4000-8000-000000000001");
    },
  }));

  const response = await handler(new Request("https://school.example/v1/me", {
    headers: { authorization: "Bearer provider-token" },
  }));
  const body = await response.json() as Record<string, unknown>;

  assert.equal(response.status, 200);
  assert.equal(receivedIdentity, "firebase-user-123");
  assert.deepEqual(body.user, {
    id: "00000000-0000-4000-8000-000000000001",
    display_name: "Approved School Administrator",
    account_active: true,
  });
  assert.deepEqual(body.memberships, []);
});

test("invitation redemption uses the authenticated Firebase subject in the fetch adapter", async () => {
  let statement = "";
  let values: unknown[] = [];
  const handler = createApiFetchHandler(dependencies({
    withIdentity: async (work) => work({
      query: async (sql, queryValues = []) => {
        statement = sql;
        values = queryValues;
        return { rows: [{ accepted: true }] };
      },
    }),
  }));
  const code = "a".repeat(43);
  const response = await handler(new Request("https://school.example/v1/member-invitations/redeem", {
    method: "POST",
    headers: {
      authorization: "Bearer provider-token",
      "content-type": "application/json",
    },
    body: JSON.stringify({ code }),
  }));
  const body = await response.json() as Record<string, unknown>;

  assert.equal(response.status, 200);
  assert.equal(body.accepted, true);
  assert.match(statement, /redeem_school_member_invitation/);
  assert.deepEqual(values, [
    "firebase-user-123",
    (await import("node:crypto")).createHash("sha256").update(code, "utf8").digest("hex"),
  ]);
});

test("mutating endpoints require JSON content type", async () => {
  const handler = createApiFetchHandler(dependencies());
  const response = await handler(new Request(
    "https://school.example/v1/schools/00000000-0000-4000-8000-000000000001/students",
    { method: "POST", body: "{}", headers: { authorization: "Bearer token" } },
  ));
  const body = await response.json() as Record<string, unknown>;

  assert.equal(response.status, 415);
  assert.equal(body.code, "JSON_REQUIRED");
});

test("mutating endpoints reject bodies larger than the shared API limit", async () => {
  const handler = createApiFetchHandler(dependencies());
  const response = await handler(new Request(
    "https://school.example/v1/schools/00000000-0000-4000-8000-000000000001/students",
    {
      method: "POST",
      body: JSON.stringify({ displayName: "x".repeat(270_000) }),
      headers: {
        authorization: "Bearer token",
        "content-type": "application/json",
      },
    },
  ));
  const body = await response.json() as Record<string, unknown>;

  assert.equal(response.status, 413);
  assert.equal(body.code, "BODY_TOO_LARGE");
});
