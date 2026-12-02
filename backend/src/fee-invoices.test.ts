import assert from "node:assert/strict";
import { test } from "node:test";
import type { Queryable } from "./database.js";
import { createFeeInvoice, FeeInvoiceInputError, parseFeeInvoiceInput } from "./fee-invoices.js";

const valid = {
  studentId: "10000000-0000-4000-8000-000000000051",
  academicYearId: "10000000-0000-4000-8000-000000000021",
  termId: "10000000-0000-4000-8000-000000000031",
  description: "Term 1 tuition",
  amountDuePesewas: 125000,
  dueDate: "2027-01-15",
};

test("invoice parser accepts a valid GHS amount and trims description", () => {
  const parsed = parseFeeInvoiceInput(valid);
  assert.equal(parsed.description, "Term 1 tuition");
  assert.equal(parsed.amountDuePesewas, 125000);
});

test("invoice parser rejects client-supplied school or creator identity", () => {
  assert.throws(() => parseFeeInvoiceInput({ ...valid, schoolId: "forged" }), FeeInvoiceInputError);
  assert.throws(() => parseFeeInvoiceInput({ ...valid, createdBy: "forged" }), FeeInvoiceInputError);
});

test("invoice parser rejects fractions, zero and impossible due dates", () => {
  assert.throws(() => parseFeeInvoiceInput({ ...valid, amountDuePesewas: 10.5 }), FeeInvoiceInputError);
  assert.throws(() => parseFeeInvoiceInput({ ...valid, amountDuePesewas: 0 }), FeeInvoiceInputError);
  assert.throws(() => parseFeeInvoiceInput({ ...valid, dueDate: "2027-02-30" }), FeeInvoiceInputError);
});

test("invoice creator uses server-provided school and administrator identity", async () => {
  let values: unknown[] = [];
  let sql = "";
  const db: Queryable = {
    async query(statement, params) {
      sql = statement;
      values = params ?? [];
      return { rows: [{ invoiceId: String(values[0]), invoiceNumber: String(values[5]), status: "issued" }] };
    },
  };
  const parsed = parseFeeInvoiceInput(valid);
  const result = await createFeeInvoice(
    db,
    "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000011",
    parsed,
  );
  assert.equal(result.status, "issued");
  assert.match(result.invoiceNumber, /^INV-/);
  assert.match(sql, /created_by/);
  assert.equal(values[1], "10000000-0000-4000-8000-000000000001");
  assert.equal(values[9], "10000000-0000-4000-8000-000000000011");
});
