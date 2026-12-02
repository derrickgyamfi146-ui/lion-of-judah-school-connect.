import { randomUUID } from "node:crypto";
import type { Queryable } from "./database.js";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const DATE = /^\d{4}-\d{2}-\d{2}$/;

export interface FeeInvoiceInput {
  studentId: string;
  academicYearId: string;
  termId: string;
  description: string;
  amountDuePesewas: number;
  dueDate: string | null;
}

export class FeeInvoiceInputError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "FeeInvoiceInputError";
  }
}

export function parseFeeInvoiceInput(value: unknown): FeeInvoiceInput {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new FeeInvoiceInputError("Provide an invoice object.");
  }
  const body = value as Record<string, unknown>;
  if ("schoolId" in body || "createdBy" in body || "actorUserId" in body) {
    throw new FeeInvoiceInputError("School and creator identity come from the authenticated request.");
  }
  const { studentId, academicYearId, termId, description, amountDuePesewas, dueDate } = body;
  if ([studentId, academicYearId, termId].some((id) => typeof id !== "string" || !UUID.test(id))) {
    throw new FeeInvoiceInputError("Student, academic year and term must be valid IDs.");
  }
  if (typeof description !== "string" || description.trim().length < 1 || description.trim().length > 240) {
    throw new FeeInvoiceInputError("Invoice description must be between 1 and 240 characters.");
  }
  if (typeof amountDuePesewas !== "number" || !Number.isSafeInteger(amountDuePesewas) || amountDuePesewas <= 0) {
    throw new FeeInvoiceInputError("Invoice amount must be a positive whole number of pesewas.");
  }
  if (dueDate !== undefined && dueDate !== null) {
    if (typeof dueDate !== "string" || !DATE.test(dueDate)) {
      throw new FeeInvoiceInputError("Due date must use YYYY-MM-DD.");
    }
    const parsed = new Date(`${dueDate}T00:00:00.000Z`);
    if (!Number.isFinite(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== dueDate) {
      throw new FeeInvoiceInputError("Due date is not a real calendar date.");
    }
  }
  return {
    studentId: studentId as string,
    academicYearId: academicYearId as string,
    termId: termId as string,
    description: description.trim(),
    amountDuePesewas,
    dueDate: typeof dueDate === "string" ? dueDate : null,
  };
}

export async function createFeeInvoice(
  db: Queryable,
  schoolId: string,
  actorUserId: string,
  input: FeeInvoiceInput,
): Promise<{ invoiceId: string; invoiceNumber: string; status: "issued" }> {
  const invoiceId = randomUUID();
  // UUID suffix gives a collision-resistant, readable invoice number without a paid numbering service.
  const invoiceNumber = `INV-${invoiceId.toUpperCase()}`;
  const result = await db.query(
    `INSERT INTO public.fee_invoices(
       id, school_id, student_id, academic_year_id, term_id, invoice_number,
       description, amount_due_pesewas, due_date, invoice_status, created_by
     ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,'issued',$10)
     RETURNING id::text AS "invoiceId", invoice_number AS "invoiceNumber", invoice_status AS status`,
    [
      invoiceId, schoolId, input.studentId, input.academicYearId, input.termId,
      invoiceNumber, input.description, input.amountDuePesewas, input.dueDate, actorUserId,
    ],
  );
  const row = result.rows[0];
  if (!row || typeof row.invoiceId !== "string" || typeof row.invoiceNumber !== "string") {
    throw new Error("Invoice could not be created.");
  }
  return { invoiceId: row.invoiceId, invoiceNumber: row.invoiceNumber, status: "issued" };
}
