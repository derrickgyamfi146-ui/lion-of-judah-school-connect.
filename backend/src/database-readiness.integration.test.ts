import assert from "node:assert/strict";
import { Client } from "pg";
import test from "node:test";

import { isSchoolDatabaseReady } from "./database-readiness.js";

const runtimeUrl = process.env.READINESS_TEST_DATABASE_URL;
const nonMemberUrl = process.env.READINESS_TEST_NON_MEMBER_DATABASE_URL;
const noSetUrl = process.env.READINESS_TEST_NO_SET_DATABASE_URL;
const adminUrl = process.env.READINESS_TEST_ADMIN_DATABASE_URL;

function asQueryable(client: Client) {
  return {
    async query(sql: string) {
      const result = await client.query(sql);
      return { rows: result.rows as Record<string, unknown>[] };
    },
  };
}

async function withClient<T>(
  connectionString: string,
  work: (client: Client) => Promise<T>,
): Promise<T> {
  const client = new Client({ connectionString, ssl: false });
  await client.connect();
  try {
    return await work(client);
  } finally {
    await client.end();
  }
}

test(
  "PostgreSQL accepts a restricted login that can SET ROLE school_app_api",
  { skip: !runtimeUrl },
  async () => {
    await withClient(runtimeUrl!, async (client) => {
      assert.equal(await isSchoolDatabaseReady(asQueryable(client)), true);
    });
  },
);

test(
  "PostgreSQL readiness rejects a login that is not a member of school_app_api",
  { skip: !nonMemberUrl },
  async () => {
    await withClient(nonMemberUrl!, async (client) => {
      assert.equal(await isSchoolDatabaseReady(client), false);
    });
  },
);

test(
  "PostgreSQL readiness rejects membership without SET permission",
  { skip: !noSetUrl },
  async () => {
    await withClient(noSetUrl!, async (client) => {
      assert.equal(await isSchoolDatabaseReady(client), false);
    });
  },
);

test(
  "PostgreSQL readiness rejects a protected table with row-level security disabled",
  { skip: !runtimeUrl || !adminUrl },
  async () => {
    await withClient(runtimeUrl!, async (runtime) => {
      await withClient(adminUrl!, async (admin) => {
        await admin.query(
          "ALTER TABLE public.school_classes DISABLE ROW LEVEL SECURITY",
        );
        try {
          assert.equal(await isSchoolDatabaseReady(asQueryable(runtime)), false);
        } finally {
          await admin.query(
            "ALTER TABLE public.school_classes ENABLE ROW LEVEL SECURITY",
          );
        }
        assert.equal(await isSchoolDatabaseReady(runtime), true);
      });
    });
  },
);
