import { createHash } from "node:crypto";
import type { Queryable } from "./database.js";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export interface FeePaymentReversalOperation {
  operationId: string;
  reason: string;
}

export class FeePaymentReversalInputError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "FeePaymentReversalInputError";
  }
}

export class FeePaymentNotFoundError extends Error {
  constructor() {
    super("The recorded payment could not be found in this school.");
    this.name = "FeePaymentNotFoundError";
  }
}

export class FeePaymentAlreadyReversedError extends Error {
  constructor() {
    super("This recorded payment has already been reversed.");
    this.name = "FeePaymentAlreadyReversedError";
  }
}

export class FeePaymentReversalConflictError extends Error {
  constructor() {
    super("This reversal operation ID was already used for a different operation.");
    this.name = "FeePaymentReversalConflictError";
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function codeOf(error: unknown): string | undefined {
  if (!isRecord(error) || typeof error.code !== "string") return undefined;
  return error.code;
}

function objectValue(value: unknown): Record<string, unknown> {
  if (typeof value === "string") {
    try {
      const parsed: unknown = JSON.parse(value);
      return isRecord(parsed) ? parsed : {};
    } catch {
      return {};
    }
  }
  return isRecord(value) ? value : {};
}

export function parseFeePaymentReversalOperation(value: unknown): FeePaymentReversalOperation {
  if (!isRecord(value)) {
    throw new FeePaymentReversalInputError("Provide a payment reversal object.");
  }
  if (
    "schoolId" in value || "paymentId" in value || "reversedBy" in value
    || "actorUserId" in value || "userId" in value || "amountReversedPesewas" in value
  ) {
    throw new FeePaymentReversalInputError(
      "School, payment, amount and administrator identity come from the trusted server.",
    );
  }
  const { operationId, reason } = value;
  if (typeof operationId !== "string" || !UUID.test(operationId)) {
    throw new FeePaymentReversalInputError("The reversal operation ID must be a valid UUID.");
  }
  if (typeof reason !== "string" || reason.trim().length < 3 || reason.trim().length > 500) {
    throw new FeePaymentReversalInputError("Enter a reversal reason between 3 and 500 characters.");
  }
  return { operationId, reason: reason.trim() };
}

export async function reverseFeePayment(
  db: Queryable,
  schoolId: string,
  actorUserId: string,
  paymentId: string,
  operation: FeePaymentReversalOperation,
): Promise<{
  status: "accepted" | "already_applied";
  reversalId: string;
  paymentId: string;
  invoiceId: string;
  receiptNumber: string;
  amountReversedPesewas: number;
  reason: string;
}> {
  if (!UUID.test(schoolId) || !UUID.test(actorUserId) || !UUID.test(paymentId)) {
    throw new FeePaymentReversalInputError("School, administrator and payment IDs must be valid UUIDs.");
  }
  const payloadHash = createHash("sha256")
    .update(JSON.stringify({ operationId: operation.operationId, paymentId, reason: operation.reason }))
    .digest("hex");

  await db.query(
    "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))",
    [operation.operationId],
  );

  const previous = await db.query(
    `SELECT school_id::text AS "schoolId", actor_user_id::text AS "actorUserId",
            operation_type AS "operationType", payload_sha256 AS "payloadHash",
            outcome_status AS "outcomeStatus", outcome_json AS "outcome"
       FROM public.sync_operation_receipts
      WHERE operation_id = $1`,
    [operation.operationId],
  );
  if (previous.rows[0]) {
    const row = previous.rows[0];
    if (
      row.schoolId !== schoolId || row.actorUserId !== actorUserId
      || row.operationType !== "fee.payment.reverse"
      || String(row.payloadHash).trim() !== payloadHash
      || row.outcomeStatus !== "accepted"
    ) {
      throw new FeePaymentReversalConflictError();
    }
    const outcome = objectValue(row.outcome);
    if (
      typeof outcome.reversalId !== "string"
      || typeof outcome.paymentId !== "string"
      || typeof outcome.invoiceId !== "string"
      || typeof outcome.receiptNumber !== "string"
      || typeof outcome.amountReversedPesewas !== "number"
      || typeof outcome.reason !== "string"
    ) {
      throw new FeePaymentReversalConflictError();
    }
    return {
      status: "already_applied",
      reversalId: outcome.reversalId,
      paymentId: outcome.paymentId,
      invoiceId: outcome.invoiceId,
      receiptNumber: outcome.receiptNumber,
      amountReversedPesewas: outcome.amountReversedPesewas,
      reason: outcome.reason,
    };
  }

  const paymentResult = await db.query(
    `SELECT fp.invoice_id::text AS "invoiceId",
            fp.amount_paid_pesewas::text AS "amountPaidPesewas",
            fp.receipt_number AS "receiptNumber"
       FROM public.fee_payments fp
      WHERE fp.school_id = $1 AND fp.id = $2
      FOR UPDATE`,
    [schoolId, paymentId],
  );
  const payment = paymentResult.rows[0];
  if (!payment) throw new FeePaymentNotFoundError();

  const existingReversal = await db.query(
    `SELECT id::text AS id
       FROM public.fee_payment_reversals
      WHERE school_id = $1 AND payment_id = $2
      LIMIT 1`,
    [schoolId, paymentId],
  );
  if (existingReversal.rows[0]) throw new FeePaymentAlreadyReversedError();

  const invoiceId = payment.invoiceId;
  const receiptNumber = payment.receiptNumber;
  const amountReversedPesewas = Number(payment.amountPaidPesewas);
  if (
    typeof invoiceId !== "string" || typeof receiptNumber !== "string"
    || !Number.isSafeInteger(amountReversedPesewas) || amountReversedPesewas <= 0
  ) {
    throw new Error("The original payment record contains invalid values.");
  }

  await db.query("SAVEPOINT fee_payment_reversal_operation");
  try {
    const inserted = await db.query(
      `INSERT INTO public.fee_payment_reversals(
         school_id, payment_id, invoice_id, amount_reversed_pesewas,
         reason, reversed_by, operation_id
       ) VALUES ($1,$2,$3,$4,$5,$6,$7)
       RETURNING id::text AS "reversalId"`,
      [
        schoolId, paymentId, invoiceId, amountReversedPesewas,
        operation.reason, actorUserId, operation.operationId,
      ],
    );
    const reversalId = inserted.rows[0]?.reversalId;
    if (typeof reversalId !== "string") {
      throw new Error("The payment reversal could not be recorded.");
    }

    const outcome = {
      reversalId,
      paymentId,
      invoiceId,
      receiptNumber,
      amountReversedPesewas,
      reason: operation.reason,
    };
    await db.query(
      `INSERT INTO public.sync_operation_receipts(
         operation_id, school_id, actor_user_id, operation_type,
         payload_sha256, outcome_status, outcome_json
       ) VALUES ($1,$2,$3,'fee.payment.reverse',$4,'accepted',$5::jsonb)`,
      [
        operation.operationId, schoolId, actorUserId,
        payloadHash, JSON.stringify(outcome),
      ],
    );
    await db.query(
      `INSERT INTO public.audit_events(
         school_id, actor_user_id, action, entity_type, entity_id, details
       ) VALUES ($1,$2,'fee_payment_reversed','fee_payment',$3,$4::jsonb)`,
      [
        schoolId, actorUserId, paymentId,
        JSON.stringify({
          reversalId,
          invoiceId,
          receiptNumber,
          amountReversedPesewas,
          reason: operation.reason,
        }),
      ],
    );
    await db.query("RELEASE SAVEPOINT fee_payment_reversal_operation");
    return { status: "accepted", ...outcome };
  } catch (error) {
    await db.query("ROLLBACK TO SAVEPOINT fee_payment_reversal_operation");
    await db.query("RELEASE SAVEPOINT fee_payment_reversal_operation");
    if (codeOf(error) === "23505") throw new FeePaymentAlreadyReversedError();
    if (codeOf(error) === "23514") {
      throw new FeePaymentReversalInputError("The payment reversal does not match the original payment.");
    }
    if (codeOf(error) === "P0002") throw new FeePaymentNotFoundError();
    throw error;
  }
}
