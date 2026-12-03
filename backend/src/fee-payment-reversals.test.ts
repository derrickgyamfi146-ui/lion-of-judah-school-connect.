import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { test } from "node:test";
import type { Queryable } from "./database.js";
import {
  FeePaymentAlreadyReversedError,
  FeePaymentNotFoundError,
  FeePaymentReversalConflictError,
  FeePaymentReversalInputError,
  parseFeePaymentReversalOperation,
  reverseFeePayment,
} from "./fee-payment-reversals.js";

const schoolId = "10000000-0000-4000-8000-000000000001";
const actorUserId = "10000000-0000-4000-8000-000000000011";
const paymentId = "20000000-0000-4000-8000-000000000101";
const invoiceId = "30000000-0000-4000-8000-000000000101";
const reversalId = "40000000-0000-4000-8000-000000000101";
const operation = {
  operationId: "50000000-0000-4000-8000-000000000101",
  reason: "Duplicate manual payment entry",
};

test("reversal parser rejects client-supplied payment or administrator identity", () => {
  assert.throws(
    () => parseFeePaymentReversalOperation({ ...operation, paymentId }),
    FeePaymentReversalInputError,
  );
  assert.throws(
    () => parseFeePaymentReversalOperation({ ...operation, reversedBy: actorUserId }),
    FeePaymentReversalInputError,
  );
});

test("reversal parser requires a valid operation ID and a meaningful reason", () => {
  assert.throws(
    () => parseFeePaymentReversalOperation({ ...operation, operationId: "not-a-uuid" }),
    FeePaymentReversalInputError,
  );
  assert.throws(
    () => parseFeePaymentReversalOperation({ ...operation, reason: "  " }),
    FeePaymentReversalInputError,
  );
  assert.throws(
    () => parseFeePaymentReversalOperation({ ...operation, reason: "x".repeat(501) }),
    FeePaymentReversalInputError,
  );
  assert.deepEqual(
    parseFeePaymentReversalOperation({ ...operation, reason: "  Duplicate entry  " }),
    { ...operation, reason: "Duplicate entry" },
  );
});

test("payment reversal, idempotency receipt and audit event are written together", async () => {
  const statements: string[] = [];
  let auditValues: unknown[] | undefined;
  const db: Queryable = {
    async query(sql, values) {
      statements.push(sql);
      if (sql.includes("FROM public.sync_operation_receipts")) return { rows: [] };
      if (sql.includes("FROM public.fee_payments fp")) {
        return { rows: [{
          invoiceId,
          amountPaidPesewas: "12550",
          receiptNumber: "RCPT-ORIGINAL-001",
        }] };
      }
      if (sql.includes("FROM public.fee_payment_reversals")) return { rows: [] };
      if (sql.includes("INSERT INTO public.fee_payment_reversals")) {
        return { rows: [{ reversalId }] };
      }
      if (sql.includes("INSERT INTO public.audit_events")) {
        auditValues = values;
      }
      return { rows: [] };
    },
  };

  const result = await reverseFeePayment(
    db,
    schoolId,
    actorUserId,
    paymentId,
    parseFeePaymentReversalOperation(operation),
  );

  assert.equal(result.status, "accepted");
  assert.equal(result.reversalId, reversalId);
  assert.equal(result.paymentId, paymentId);
  assert.equal(result.invoiceId, invoiceId);
  assert.equal(result.receiptNumber, "RCPT-ORIGINAL-001");
  assert.equal(result.amountReversedPesewas, 12550);
  assert.equal(result.reason, operation.reason);
  const reversalInsert = statements.findIndex((sql) => sql.includes("INSERT INTO public.fee_payment_reversals"));
  const receiptInsert = statements.findIndex((sql) => sql.includes("INSERT INTO public.sync_operation_receipts"));
  const auditInsert = statements.findIndex((sql) => sql.includes("INSERT INTO public.audit_events"));
  assert.ok(reversalInsert >= 0 && receiptInsert > reversalInsert && auditInsert > receiptInsert);
  assert.equal(auditValues?.[0], schoolId);
  assert.equal(auditValues?.[1], actorUserId);
  assert.equal(auditValues?.[2], paymentId);
  assert.deepEqual(JSON.parse(String(auditValues?.[3])), {
    reversalId,
    invoiceId,
    receiptNumber: "RCPT-ORIGINAL-001",
    amountReversedPesewas: 12550,
    reason: operation.reason,
  });
});

test("retrying the same reversal returns the original outcome without inserting again", async () => {
  const parsed = parseFeePaymentReversalOperation(operation);
  const payloadHash = createHash("sha256")
    .update(JSON.stringify({
      operationId: parsed.operationId,
      paymentId,
      reason: parsed.reason,
    }))
    .digest("hex");
  const statements: string[] = [];
  const db: Queryable = {
    async query(sql) {
      statements.push(sql);
      if (sql.includes("FROM public.sync_operation_receipts")) {
        return { rows: [{
          schoolId,
          actorUserId,
          operationType: "fee.payment.reverse",
          payloadHash,
          outcomeStatus: "accepted",
          outcome: {
            reversalId,
            paymentId,
            invoiceId,
            receiptNumber: "RCPT-ORIGINAL-001",
            amountReversedPesewas: 12550,
            reason: parsed.reason,
          },
        }] };
      }
      return { rows: [] };
    },
  };

  const result = await reverseFeePayment(db, schoolId, actorUserId, paymentId, parsed);

  assert.equal(result.status, "already_applied");
  assert.equal(result.reversalId, reversalId);
  assert.equal(statements.some((sql) => sql.includes("INSERT INTO public.fee_payment_reversals")), false);
  assert.equal(statements.some((sql) => sql.includes("INSERT INTO public.audit_events")), false);
});

test("reusing the operation ID with changed details is a conflict", async () => {
  const parsed = parseFeePaymentReversalOperation(operation);
  const db: Queryable = {
    async query(sql) {
      if (sql.includes("FROM public.sync_operation_receipts")) {
        return { rows: [{
          schoolId,
          actorUserId,
          operationType: "fee.payment.reverse",
          payloadHash: "a".repeat(64),
          outcomeStatus: "accepted",
          outcome: {
            reversalId,
            paymentId,
            invoiceId,
            receiptNumber: "RCPT-ORIGINAL-001",
            amountReversedPesewas: 12550,
            reason: parsed.reason,
          },
        }] };
      }
      return { rows: [] };
    },
  };
  await assert.rejects(
    reverseFeePayment(db, schoolId, actorUserId, paymentId, parsed),
    FeePaymentReversalConflictError,
  );
});

test("an already reversed payment cannot be reversed a second time", async () => {
  const db: Queryable = {
    async query(sql) {
      if (sql.includes("FROM public.sync_operation_receipts")) return { rows: [] };
      if (sql.includes("FROM public.fee_payments fp")) {
        return { rows: [{
          invoiceId,
          amountPaidPesewas: "12550",
          receiptNumber: "RCPT-ORIGINAL-001",
        }] };
      }
      if (sql.includes("FROM public.fee_payment_reversals")) return { rows: [{ id: reversalId }] };
      return { rows: [] };
    },
  };
  await assert.rejects(
    reverseFeePayment(
      db,
      schoolId,
      actorUserId,
      paymentId,
      parseFeePaymentReversalOperation(operation),
    ),
    FeePaymentAlreadyReversedError,
  );
});

test("reversal fails clearly when the payment belongs to no payment record in this school", async () => {
  const db: Queryable = {
    async query(sql) {
      if (sql.includes("FROM public.sync_operation_receipts")) return { rows: [] };
      if (sql.includes("FROM public.fee_payments fp")) return { rows: [] };
      return { rows: [] };
    },
  };
  await assert.rejects(
    reverseFeePayment(
      db,
      schoolId,
      actorUserId,
      paymentId,
      parseFeePaymentReversalOperation(operation),
    ),
    FeePaymentNotFoundError,
  );
});
