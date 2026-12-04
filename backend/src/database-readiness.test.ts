import assert from "node:assert/strict";
import { test } from "node:test";

import { isSchoolDatabaseReady } from "./database-readiness.js";

test("school database readiness passes only when the database reports every gate satisfied", async () => {
  let queryText = "";
  const ready = await isSchoolDatabaseReady({
    async query(sql) {
      queryText = sql;
      return { rows: [{ ready: true }] };
    },
  });

  assert.equal(ready, true);
  assert.match(queryText, /rolsuper/);
  assert.match(queryText, /rolbypassrls/);
  assert.match(queryText, /pg_has_role/);
  assert.match(queryText, /server_version_num/);
  assert.match(queryText, /'SET'/);
  assert.match(queryText, /'MEMBER'/);
  assert.match(queryText, /relowner/);
  assert.match(queryText, /relrowsecurity/);
  assert.match(queryText, /admin_activation_codes/);
  assert.match(queryText, /redeem_initial_school_admin_activation/);
  assert.match(queryText, /school_member_invitations/);
  assert.match(queryText, /issue_school_member_invitation/);
  assert.match(queryText, /list_school_member_invitations/);
  assert.match(queryText, /revoke_school_member_invitation/);
  assert.match(queryText, /redeem_school_member_invitation/);
  assert.match(queryText, /public\.fee_payment_reversals/);
  assert.match(queryText, /public\.resolve_identity_subject\(text\)/);
});

test("school database readiness fails closed when a required check is false", async () => {
  const ready = await isSchoolDatabaseReady({
    async query() {
      return { rows: [{ ready: false }] };
    },
  });

  assert.equal(ready, false);
});

test("school database readiness fails closed when the database cannot be inspected", async () => {
  const ready = await isSchoolDatabaseReady({
    async query() {
      throw new Error("synthetic connection or schema error");
    },
  });

  assert.equal(ready, false);
});

test("school database readiness fails closed when the query returns no row", async () => {
  const ready = await isSchoolDatabaseReady({
    async query() {
      return { rows: [] };
    },
  });

  assert.equal(ready, false);
});
