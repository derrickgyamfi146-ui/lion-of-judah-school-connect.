import assert from "node:assert/strict";
import { test } from "node:test";

import { createUserDatabase } from "./database.js";
import type { Pool, PoolClient } from "pg";

test("runs one-time invitation redemption in a restricted transaction without mapped user context", async () => {
  const calls: Array<{ sql: string; values?: unknown[] }> = [];
  let released = false;
  const client = {
    async query(sql: string, values?: unknown[]) {
      calls.push({ sql, ...(values ? { values } : {}) });
      if (sql.includes("redeem_school_member_invitation")) {
        return { rows: [{ accepted: true }] };
      }
      return { rows: [] };
    },
    release() {
      released = true;
    },
  };
  const pool = {
    async connect() {
      return client;
    },
  } as unknown as Pool;

  const database = createUserDatabase(pool);
  const accepted = await database.withIdentity(async (db) => {
    const result = await db.query(
      "SELECT public.redeem_school_member_invitation($1, $2) AS accepted",
      ["firebase-invitee-uid", "a".repeat(64)],
    );
    return result.rows[0]?.accepted;
  });

  assert.equal(accepted, true);
  assert.deepEqual(calls.map((call) => call.sql), [
    "BEGIN",
    "SET LOCAL ROLE school_app_api",
    "SELECT public.redeem_school_member_invitation($1, $2) AS accepted",
    "COMMIT",
  ]);
  assert.deepEqual(calls[2]?.values, ["firebase-invitee-uid", "a".repeat(64)]);
  assert.equal(calls.some((call) => call.sql.includes("resolve_identity_subject")), false);
  assert.equal(calls.some((call) => call.sql.includes("set_config('app.user_id'")), false);
  assert.equal(released, true);
});

test("rolls back unaffiliated invitation transactions on error", async () => {
  const calls: string[] = [];
  const expectedError = new Error("synthetic invitation rejection");
  const client = {
    async query(sql: string) {
      calls.push(sql);
      if (sql.includes("redeem_school_member_invitation")) throw expectedError;
      return { rows: [] };
    },
    release() {},
  };
  const database = createUserDatabase({
    async connect() { return client; },
  } as unknown as Pool);

  await assert.rejects(
    () => database.withIdentity(async (db) => {
      await db.query("SELECT public.redeem_school_member_invitation($1, $2)", ["uid", "hash"]);
    }),
    (error: unknown) => error === expectedError,
  );
  assert.deepEqual(calls, [
    "BEGIN",
    "SET LOCAL ROLE school_app_api",
    "SELECT public.redeem_school_member_invitation($1, $2)",
    "ROLLBACK",
  ]);
});
