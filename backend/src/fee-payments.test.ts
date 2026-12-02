import assert from "node:assert/strict";
import { test } from "node:test";
import type { Queryable } from "./database.js";
import {
  FeeBalanceExceededError,
  FeePaymentConflictError,
  FeePaymentInputError,
  parseFeePaymentOperation,
  recordFeePayment,
} from "./fee-payments.js";

const operation = {
  operationId: "10000000-0000-4000-8000-000000000101",
  invoiceId: "10000000-0000-4000-8000-000000000091",
  amountPaidPesewas: 25000,
  paymentMethod: "mobile_money_manual",
  referenceNote: "MoMo reference 123",
  receivedAtDevice: "2026-12-02T09:00:00.000Z",
};

test("payment parser rejects client-supplied receiving staff identity", () => {
  assert.throws(
    () => parseFeePaymentOperation({ ...operation, receivedBy: "forged-user" }),
    FeePaymentInputError,
  );
});

test("payment parser rejects non-integer or non-positive pesewa amounts", () => {
  assert.throws(() => parseFeePaymentOperation({ ...operation, amountPaidPesewas: 12.5 }), FeePaymentInputError);
  assert.throws(() => parseFeePaymentOperation({ ...operation, amountPaidPesewas: 0 }), FeePaymentInputError);
});

test("payment parser normalizes timestamps and blank reference notes", () => {
  const parsed = parseFeePaymentOperation({
    ...operation,
    referenceNote: "  ",
    receivedAtDevice: "2026-12-02T09:00:00+00:00",
  });
  assert.equal(parsed.referenceNote, null);
  assert.equal(parsed.receivedAtDevice, "2026-12-02T09:00:00.000Z");
});

test("new payment and idempotency receipt are written together", async () => {
  const statements: string[] = [];
  const db: Queryable = {
    async query(sql) {
      statements.push(sql);
      if (sql.includes("FROM public.sync_operation_receipts")) return { rows: [] };
      if (sql.includes("INSERT INTO public.fee_payments")) return { rows: [{ id: "20000000-0000-4000-8000-000000000101" }] };
      return { rows: [] };
    },
  };
  const result = await recordFeePayment(
    db,
    "10000000-0000-4000-8000-000000000001",
    "10000000-0000-4000-8000-000000000011",
    parseFeePaymentOperation(operation),
  );
  assert.equal(result.status, "accepted");
  assert.equal(result.receiptNumber, `RCPT-${operation.operationId}`);
  assert.ok(statements.some((sql) => sql.includes("INSERT INTO public.fee_payments")));
  assert.ok(statements.some((sql) => sql.includes("INSERT INTO public.sync_operation_receipts")));
  assert.ok(statements.indexOf("SAVEPOINT fee_payment_operation") < statements.findIndex((sql) => sql.includes("INSERT INTO public.fee_payments")));
});

test("a retry with the same operation returns the original receipt without inserting twice", async () => {
  const statements: string[] = [];
  const parsed = parseFeePaymentOperation(operation);
  const payloadHash = (await import("node:crypto")).createHash("sha256").update(JSON.stringify(parsed)).digest("hex");
  const db: Queryable = {
    async query(sql) {
      statements.push(sql);
      if (sql.includes("FROM public.sync_operation_receipts")) {
        return { rows: [{
          schoolId: "10000000-0000-4000-8000-000000000001",
          actorUserId: "10000000-0000-4000-8000-000000000011",
          operationType: "fee.payment.create",
          payloadHash,
          outcomeStatus: "accepted",
          outcome: { paymentId: "20000000-0000-4000-8000-000000000101", receiptNumber: `RCPT-${operation.operationId}` },
        }] };
      }
      return { rows: [] };
    },
  };
  const result = await recordFeePayment(db, "10000000-0000-4000-8000-000000000001", "10000000-0000-4000-8000-000000000011", parsed);
  assert.equal(result.status, "already_applied");
  assert.equal(result.paymentId, "20000000-0000-4000-8000-000000000101");
  assert.equal(statements.some((sql) => sql.includes("INSERT INTO public.fee_payments")), false);
});

test("reusing an operation ID with a changed amount is a conflict", async () => {
  const parsed = parseFeePaymentOperation(operation);
  const db: Queryable = {
    async query(sql) {
      if (sql.includes("FROM public.sync_operation_receipts")) {
        return { rows: [{
          schoolId: "10000000-0000-4000-8000-000000000001",
          actorUserId: "10000000-0000-4000-8000-000000000011",
          operationType: "fee.payment.create",
          payloadHash: "a".repeat(64),
          outcomeStatus: "accepted",
          outcome: { paymentId: "20000000-0000-4000-8000-000000000101", receiptNumber: "RCPT-EXISTING" },
        }] };
      }
      return { rows: [] };
    },
  };
  await assert.rejects(
    recordFeePayment(db, "10000000-0000-4000-8000-000000000001", "10000000-0000-4000-8000-000000000011", parsed),
    FeePaymentConflictError,
  );
});

test("database overpayment rejection is translated to a clear balance error", async () => {
  const db: Queryable = {
    async query(sql) {
      if (sql.includes("FROM public.sync_operation_receipts")) return { rows: [] };
      if (sql.includes("INSERT INTO public.fee_payments")) throw Object.assign(new Error("overpayment"), { code: "23514" });
      return { rows: [] };
    },
  };
  await assert.rejects(
    recordFeePayment(db, "10000000-0000-4000-8000-000000000001", "10000000-0000-4000-8000-000000000011", parseFeePaymentOperation(operation)),
    FeeBalanceExceededError,
  );
});
