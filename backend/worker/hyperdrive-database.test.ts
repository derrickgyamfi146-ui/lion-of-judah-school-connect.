import assert from "node:assert/strict";
import { test } from "node:test";

import { UnknownAccountError } from "../src/database.js";
import {
  createHyperdriveUserDatabase,
  probeHyperdrive,
  type HyperdrivePgClientFactory,
} from "./hyperdrive-database.js";

interface QueryCall {
  sql: string;
  values?: unknown[];
}

class FakeClient {
  readonly calls: QueryCall[] = [];
  connected = false;
  ended = false;
  userId: string | null = "internal-user-1";
  failOn?: string;

  async connect(): Promise<void> {
    this.connected = true;
  }

  async query(
    sql: string,
    values?: unknown[],
  ): Promise<{ rows: Record<string, unknown>[] }> {
    this.calls.push({ sql, ...(values ? { values } : {}) });
    if (this.failOn && sql.includes(this.failOn)) {
      throw new Error("synthetic database failure");
    }
    if (sql.includes("pg_roles")) return { rows: [{ ready: true }] };
    if (sql === "SELECT public.resolve_identity_subject($1) AS user_id") {
      return {
        rows: this.userId ? [{ user_id: this.userId }] : [],
      };
    }
    if (sql === "SELECT synthetic_school_data") {
      return { rows: [{ value: "synthetic-result" }] };
    }
    return { rows: [] };
  }

  async end(): Promise<void> {
    this.ended = true;
  }
}

function factoryFor(client: FakeClient, urls: string[]): HyperdrivePgClientFactory {
  return (connectionString) => {
    urls.push(connectionString);
    return client;
  };
}

test("preserves the runtime role and authenticated user transaction context", async () => {
  const client = new FakeClient();
  const urls: string[] = [];
  const database = createHyperdriveUserDatabase(
    "postgres://synthetic-user:synthetic-password@db.example.invalid/school",
    factoryFor(client, urls),
  );

  const result = await database.withUser(
    "firebase-uid-synthetic",
    async (db, userId) => {
      assert.equal(userId, "internal-user-1");
      const query = await db.query("SELECT synthetic_school_data");
      return query.rows[0]?.value;
    },
  );

  assert.equal(result, "synthetic-result");
  assert.deepEqual(urls, [
    "postgres://synthetic-user:synthetic-password@db.example.invalid/school",
  ]);
  assert.deepEqual(
    client.calls.map((call) => call.sql),
    [
      "BEGIN",
      "SET LOCAL ROLE school_app_api",
      "SELECT public.resolve_identity_subject($1) AS user_id",
      "SELECT set_config('app.user_id', $1, true)",
      "SELECT synthetic_school_data",
      "COMMIT",
    ],
  );
  assert.deepEqual(client.calls[2]?.values, ["firebase-uid-synthetic"]);
  assert.deepEqual(client.calls[3]?.values, ["internal-user-1"]);
  assert.equal(client.connected, true);
  assert.equal(client.ended, true);
});

test("permits only scoped SECURITY DEFINER invitation redemption for a new Firebase identity", async () => {
  const client = new FakeClient();
  const database = createHyperdriveUserDatabase(
    "postgres://synthetic-invitation-user",
    factoryFor(client, []),
  );

  await database.withIdentity(async (db) => {
    await db.query(
      "SELECT public.redeem_school_member_invitation($1, $2) AS accepted",
      ["firebase-new-user", "a".repeat(64)],
    );
  });

  assert.deepEqual(client.calls.map((call) => call.sql), [
    "BEGIN",
    "SET LOCAL ROLE school_app_api",
    "SELECT public.redeem_school_member_invitation($1, $2) AS accepted",
    "COMMIT",
  ]);
  assert.deepEqual(client.calls[2]?.values, ["firebase-new-user", "a".repeat(64)]);
  assert.equal(client.calls.some((call) => call.sql.includes("resolve_identity_subject")), false);
  assert.equal(client.calls.some((call) => call.sql.includes("set_config('app.user_id'")), false);
  assert.equal(client.ended, true);
});

test("rolls back and rejects an identity not provisioned in the school database", async () => {
  const client = new FakeClient();
  client.userId = null;
  const database = createHyperdriveUserDatabase(
    "postgres://synthetic-invalid-user",
    factoryFor(client, []),
  );

  await assert.rejects(
    () =>
      database.withUser("firebase-uid-not-provisioned", async () => {
        throw new Error("The work callback must not run.");
      }),
    UnknownAccountError,
  );

  assert.ok(client.calls.some((call) => call.sql === "ROLLBACK"));
  assert.ok(!client.calls.some((call) => call.sql === "COMMIT"));
  assert.equal(client.ended, true);
});

test("rolls back if route work fails and preserves the original error", async () => {
  const client = new FakeClient();
  const database = createHyperdriveUserDatabase(
    "postgres://synthetic-user",
    factoryFor(client, []),
  );
  const expectedError = new Error("synthetic route failure");

  await assert.rejects(
    () =>
      database.withUser("firebase-uid-synthetic", async () => {
        throw expectedError;
      }),
    (error: unknown) => error === expectedError,
  );

  assert.ok(client.calls.some((call) => call.sql === "ROLLBACK"));
  assert.ok(!client.calls.some((call) => call.sql === "COMMIT"));
  assert.equal(client.ended, true);
});

test("probes Hyperdrive with a restricted-role and latest-schema check", async () => {
  const client = new FakeClient();
  const ready = await probeHyperdrive(
    "postgres://synthetic-health-check",
    factoryFor(client, []),
  );

  assert.equal(ready, true);
  assert.equal(client.calls.length, 1);
  assert.match(client.calls[0]!.sql, /pg_roles/);
  assert.match(client.calls[0]!.sql, /fee_payment_reversals/);
  assert.equal(client.ended, true);
});

test("reports Hyperdrive as not ready when role or schema verification fails", async () => {
  const client = new FakeClient();
  client.failOn = "pg_roles";
  const ready = await probeHyperdrive(
    "postgres://synthetic-health-check",
    factoryFor(client, []),
  );

  assert.equal(ready, false);
  assert.equal(client.ended, true);
});

test("reports Hyperdrive as not ready when database prerequisites are incomplete", async () => {
  class MissingPrerequisiteClient extends FakeClient {
    override async query(
      sql: string,
      values?: unknown[],
    ): Promise<{ rows: Record<string, unknown>[] }> {
      this.calls.push({ sql, ...(values ? { values } : {}) });
      return sql.includes("pg_roles") ? { rows: [{ ready: false }] } : { rows: [] };
    }
  }
  const client = new MissingPrerequisiteClient();
  const ready = await probeHyperdrive(
    "postgres://synthetic-health-check",
    factoryFor(client, []),
  );

  assert.equal(ready, false);
  assert.equal(client.ended, true);
});

test("refuses an empty Hyperdrive connection string", () => {
  assert.throws(
    () => createHyperdriveUserDatabase("  ", factoryFor(new FakeClient(), [])),
    /connection string is required/,
  );
});
