import assert from "node:assert/strict";
import test from "node:test";

import {
  generateAdminActivationCode,
  hashAdminActivationCode,
  requireAdminActivationPepper,
} from "./admin-activation-code.js";

const pepper = "test-only-admin-activation-pepper-with-32-bytes-minimum";

test("generates eight-digit numeric activation PINs", () => {
  for (let attempt = 0; attempt < 200; attempt += 1) {
    const code = generateAdminActivationCode();
    assert.match(code, /^\\d{8}$/);
  }
});

test("keyed PIN digest changes when the server-side pepper changes", () => {
  const first = hashAdminActivationCode("01234567", pepper);
  const second = hashAdminActivationCode("01234567", pepper + "-different");
  assert.match(first, /^[0-9a-f]{64}$/);
  assert.notEqual(first, "01234567");
  assert.notEqual(first, second);
});

test("rejects malformed PINs and weak peppers", () => {
  assert.throws(() => hashAdminActivationCode("1234567", pepper), /eight digits/);
  assert.throws(() => hashAdminActivationCode("1234567x", pepper), /eight digits/);
  assert.throws(() => hashAdminActivationCode("12345678", "too-short"), /at least 32/);
  assert.throws(() => requireAdminActivationPepper(""), /at least 32/);
});
