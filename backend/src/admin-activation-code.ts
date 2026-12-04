import { createHmac, randomInt } from "node:crypto";

export const ADMIN_ACTIVATION_PIN_LENGTH = 8;

/**
 * The numeric activation PIN is short for human entry, so its database digest
 * is keyed with a server-side pepper. The pepper must be the same in the
 * trusted bootstrap CLI and every API instance, and must never be committed.
 */
export function requireAdminActivationPepper(value: string | undefined): string {
  const pepper = value?.trim() ?? "";
  if (Buffer.byteLength(pepper, "utf8") < 32) {
    throw new Error("ADMIN_ACTIVATION_PEPPER must contain at least 32 UTF-8 bytes.");
  }
  return pepper;
}

/** Generates an eight-digit, zero-padded PIN using Node's cryptographic RNG. */
export function generateAdminActivationCode(): string {
  return randomInt(0, 100_000_000).toString().padStart(ADMIN_ACTIVATION_PIN_LENGTH, "0");
}

/** Returns a keyed digest so a database-only leak cannot enumerate PINs offline. */
export function hashAdminActivationCode(code: string, pepper: string | undefined): string {
  if (!/^\d{8}$/.test(code)) {
    throw new TypeError("Administrator activation PIN must be exactly eight digits.");
  }
  return createHmac("sha256", requireAdminActivationPepper(pepper))
    .update(code, "utf8")
    .digest("hex");
}
