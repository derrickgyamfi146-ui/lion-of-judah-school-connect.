import assert from "node:assert/strict";
import { test } from "node:test";
import { AuthenticatedRequestRateLimiter } from "./request-rate-limiter.js";

test("allows requests up to the configured per-account limit", () => {
  const limiter = new AuthenticatedRequestRateLimiter(2, 1_000);
  assert.deepEqual(limiter.consume("account-a", 10), { allowed: true, retryAfterSeconds: 0 });
  assert.deepEqual(limiter.consume("account-a", 11), { allowed: true, retryAfterSeconds: 0 });
  assert.deepEqual(limiter.consume("account-a", 12), { allowed: false, retryAfterSeconds: 1 });
});

test("resets an account window after expiry", () => {
  const limiter = new AuthenticatedRequestRateLimiter(1, 1_000);
  assert.equal(limiter.consume("account-a", 10).allowed, true);
  assert.equal(limiter.consume("account-a", 1_009).allowed, false);
  assert.equal(limiter.consume("account-a", 1_010).allowed, true);
});

test("keeps separate accounts on separate limits", () => {
  const limiter = new AuthenticatedRequestRateLimiter(1, 1_000);
  assert.equal(limiter.consume("account-a", 10).allowed, true);
  assert.equal(limiter.consume("account-b", 10).allowed, true);
  assert.equal(limiter.consume("account-a", 11).allowed, false);
});

test("bounds tracked account state", () => {
  const limiter = new AuthenticatedRequestRateLimiter(10, 1_000, 2);
  limiter.consume("account-a", 10);
  limiter.consume("account-b", 10);
  limiter.consume("account-c", 10);
  assert.equal(limiter.consume("account-c", 11).allowed, true);
});

test("rejects invalid limiter configuration and blank subjects", () => {
  assert.throws(() => new AuthenticatedRequestRateLimiter(0), RangeError);
  const limiter = new AuthenticatedRequestRateLimiter();
  assert.throws(() => limiter.consume("  "), TypeError);
});
