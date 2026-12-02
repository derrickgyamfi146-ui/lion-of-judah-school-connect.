import { createHash } from "node:crypto";
import type { Queryable } from "./database.js";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const METHODS = new Set(["cash", "bank_transfer", "mobile_money_manual", "cheque", "other"]);

type PaymentMethod = "cash" | "bank_transfer" | "mobile_money_manual" | "cheque" | "other";

export interface FeePaymentOperation {
  operationId: string;
  invoiceId: string;
  amountPaidPesewas: number;
  paymentMethod: PaymentMethod;
  referenceNote: string | null;
  receivedAtDevice: string;
}

export class FeePaymentInputError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "FeePaymentInputError";
  }
}

export class FeeBalanceExceededError extends Error {
  constructor() {
    super("This payment is greater than the invoice balance remaining.");
    this.name = "FeeBalanceExceededError";
  }
}

export class FeePaymentConflictError extends Error {
  constructor() {
    super("This payment operation ID was already used for a different operation.");
    this.name = "FeePaymentConflictError";
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function codeOf(error: unknown): string | undefined {
  if (!isRecord(error) || typeof error.code !== "string") return undefined;
  return error.code;
}

export function parseFeePaymentOperation(value: unknown): FeePaymentOperation {
  if (!isRecord(value)) throw new FeePaymentInputError("Provide a payment operation object.");
  if ("receivedBy" in value || "actorUserId" in value || "userId" in value) {
    throw new FeePaymentInputError("The receiving staff identity comes from the signed-in account.");
  }
  const { operationId, invoiceId, amountPaidPesewas, paymentMethod, referenceNote, receivedAtDevice } = value;
  if (typeof operationId !== "string" || !UUID.test(operationId)
    || typeof invoiceId !== "string" || !UUID.test(invoiceId)) {
    throw new FeePaymentInputError("The operation and invoice IDs must be valid UUIDs.");
  }
  if (typeof amountPaidPesewas !== "number" || !Number.isSafeInteger(amountPaidPesewas)
    || amountPaidPesewas <= 0) {
    throw new FeePaymentInputError("Enter a positive payment amount in pesewas.");
  }
  if (typeof paymentMethod !== "string" || !METHODS.has(paymentMethod)) {
    throw new FeePaymentInputError("Choose a supported manual payment method.");
  }
  if (referenceNote !== undefined && referenceNote !== null
    && (typeof referenceNote !== "string" || referenceNote.length > 240)) {
    throw new FeePaymentInputError("The payment reference must be 240 characters or fewer.");
  }
  if (typeof receivedAtDevice !== "string" || !Number.isFinite(Date.parse(receivedAtDevice))) {
    throw new FeePaymentInputError("Provide a valid payment date and time.");
  }
  return {
    operationId,
    invoiceId,
    amountPaidPesewas,
    paymentMethod: paymentMethod as PaymentMethod,
    referenceNote: typeof referenceNote === "string" ? referenceNote.trim() || null : null,
    receivedAtDevice: new Date(receivedAtDevice).toISOString(),
  };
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

export async function recordFeePayment(
  db: Queryable,
  schoolId: string,
  actorUserId: string,
  operation: FeePaymentOperation,
): Promise<{
  status: "accepted" | "already_applied";
  paymentId: string;
  receiptNumber: string;
}> {
  const payloadHash = createHash("sha256").update(JSON.stringify(operation)).digest("hex");
  await db.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [operation.operationId]);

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
    if (row.schoolId !== schoolId || row.actorUserId !== actorUserId
      || row.operationType !== "fee.payment.create" || String(row.payloadHash).trim() !== payloadHash
      || row.outcomeStatus !== "accepted") {
      throw new FeePaymentConflictError();
    }
    const outcome = objectValue(row.outcome);
    if (typeof outcome.paymentId !== "string" || typeof outcome.receiptNumber !== "string") {
      throw new FeePaymentConflictError();
    }
    return { status: "already_applied", paymentId: outcome.paymentId, receiptNumber: outcome.receiptNumber };
  }

  const receiptNumber = `RCPT-${operation.operationId}`;
  await db.query("SAVEPOINT fee_payment_operation");
  try {
    const inserted = await db.query(
      `INSERT INTO public.fee_payments(
         school_id, invoice_id, student_id, amount_paid_pesewas, payment_method,
         receipt_number, reference_note, received_by, operation_id, received_at_device
       )
       SELECT $1, fi.id, fi.student_id, $3, $4, $5, $6, $7, $8, $9
         FROM public.fee_invoices fi
        WHERE fi.school_id = $1 AND fi.id = $2 AND fi.invoice_status = 'issued'
       RETURNING id::text AS id`,
      [
        schoolId, operation.invoiceId, operation.amountPaidPesewas, operation.paymentMethod,
        receiptNumber, operation.referenceNote, actorUserId, operation.operationId,
        operation.receivedAtDevice,
      ],
    );
    const paymentId = inserted.rows[0]?.id;
    if (typeof paymentId !== "string") {
      throw Object.assign(new Error("The issued invoice could not be found."), { code: "P0002" });
    }
    await db.query(
      `INSERT INTO public.sync_operation_receipts(
         operation_id, school_id, actor_user_id, operation_type,
         payload_sha256, outcome_status, outcome_json
       ) VALUES ($1,$2,$3,'fee.payment.create',$4,'accepted',$5::jsonb)`,
      [operation.operationId, schoolId, actorUserId, payloadHash, JSON.stringify({ paymentId, receiptNumber })],
    );
    await db.query("RELEASE SAVEPOINT fee_payment_operation");
    return { status: "accepted", paymentId, receiptNumber };
  } catch (error) {
    await db.query("ROLLBACK TO SAVEPOINT fee_payment_operation");
    await db.query("RELEASE SAVEPOINT fee_payment_operation");
    if (codeOf(error) === "23514") throw new FeeBalanceExceededError();
    if (codeOf(error) === "23505") throw new FeePaymentConflictError();
    if (codeOf(error) === "P0002") throw new FeePaymentInputError("The invoice does not exist or is not issued.");
    throw error;
  }
}
