import assert from "node:assert/strict";
import test from "node:test";
import { mkdtemp, mkdir, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { listMigrations, stripTransactionEnvelope } from "./migrate.mjs";

test("removes only the outer transaction wrapper and keeps inner PL/pgSQL blocks", () => {
  const sql = [
    "-- synthetic migration",
    "BEGIN;",
    "CREATE TABLE sample (id integer);",
    "DO $$",
    "BEGIN",
    "  INSERT INTO sample(id) VALUES (1);",
    "END $$;",
    "COMMIT;",
    "",
  ].join("\n");

  const result = stripTransactionEnvelope(sql, "0001_sample.sql");
  assert.match(result, /CREATE TABLE sample/);
  assert.match(result, /DO \$\$\s+BEGIN/);
  assert.match(result, /END \$\$;/);
  assert.doesNotMatch(result, /^BEGIN;$/m);
  assert.doesNotMatch(result, /^COMMIT;$/m);
});

test("accepts CRLF migrations and case-insensitive transaction keywords", () => {
  const result = stripTransactionEnvelope(
    "-- migration\r\n begin; \r\nCREATE TABLE sample (id integer);\r\ncommit;\r\n",
    "0002_sample.sql",
  );
  assert.match(result, /CREATE TABLE sample/);
});

test("refuses missing or repeated outer transaction boundaries", () => {
  assert.throws(
    () => stripTransactionEnvelope("CREATE TABLE sample (id integer);"),
    /exactly one outer BEGIN.*COMMIT/,
  );
  assert.throws(
    () => stripTransactionEnvelope("BEGIN;\nBEGIN;\nCOMMIT;"),
    /exactly one outer BEGIN.*COMMIT/,
  );
  assert.throws(
    () => stripTransactionEnvelope("BEGIN;\nCOMMIT;\nCOMMIT;"),
    /exactly one outer BEGIN.*COMMIT/,
  );
});

test("refuses an empty migration", () => {
  assert.throws(
    () => stripTransactionEnvelope("BEGIN;\n-- no statements\nCOMMIT;"),
    /contains no SQL statements/,
  );
});

test("requires a complete numbered migration sequence", async () => {
  const directory = await mkdtemp(join(tmpdir(), "school-migrations-"));
  try {
    await writeFile(join(directory, "0001_first.sql"), "BEGIN;\\nSELECT 1;\\nCOMMIT;");
    await writeFile(join(directory, "0003_third.sql"), "BEGIN;\\nSELECT 3;\\nCOMMIT;");
    await assert.rejects(
      listMigrations(directory),
      /Migration sequence has a gap: expected 0002, found 0003/,
    );
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
});
