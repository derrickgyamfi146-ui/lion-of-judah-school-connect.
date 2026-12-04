import assert from "node:assert/strict";
import { test } from "node:test";
import { SignJWT } from "jose";
import { createJwtAuthenticator, createLocalJwtAuthenticator } from "./auth.js";

const secret = "0123456789abcdef0123456789abcdef";
const issuer = "https://school.example.org";
const audience = "school-connect";

test("external JWT authentication requires HTTPS JWKS endpoint", () => {
  assert.throws(() => createJwtAuthenticator({
    jwksUrl: "http://identity.example.invalid/jwks",
    issuer,
    audience,
  }), /must use HTTPS/);
});

test("external JWT authentication requires HTTPS issuer", () => {
  assert.throws(() => createJwtAuthenticator({
    jwksUrl: "https://identity.example.invalid/jwks",
    issuer: "http://identity.example.invalid/",
    audience,
  }), /AUTH_ISSUER must use HTTPS/);
});

test("external JWT authentication rejects an empty audience", () => {
  assert.throws(() => createJwtAuthenticator({
    jwksUrl: "https://identity.example.invalid/jwks",
    issuer,
    audience: "  ",
  }), /AUTH_AUDIENCE must not be empty/);
});

test("local JWT authentication requires a 32-byte secret", () => {
  assert.throws(() => createLocalJwtAuthenticator({
    secret: "too-short",
    issuer,
    audience,
  }), /at least 32 bytes/);
});

test("local JWT authentication requires HTTPS issuer and non-empty audience", () => {
  assert.throws(() => createLocalJwtAuthenticator({
    secret,
    issuer: "http://school.example.org",
    audience,
  }), /LOCAL_AUTH_ISSUER must use HTTPS/);
  assert.throws(() => createLocalJwtAuthenticator({
    secret,
    issuer,
    audience: " ",
  }), /LOCAL_AUTH_AUDIENCE must not be empty/);
});

test("local authenticator accepts a correctly signed short-lived session", async () => {
  const authenticator = createLocalJwtAuthenticator({ secret, issuer, audience });
  const token = await new SignJWT({})
    .setProtectedHeader({ alg: "HS256" })
    .setSubject("local:account-123")
    .setIssuer(issuer)
    .setAudience(audience)
    .setIssuedAt()
    .setExpirationTime("10m")
    .sign(new TextEncoder().encode(secret));
  assert.equal(await authenticator.authenticate({ authorization: `Bearer ${token}` }), "local:account-123");
});

test("local authenticator rejects a token signed by a different key", async () => {
  const authenticator = createLocalJwtAuthenticator({ secret, issuer, audience });
  const token = await new SignJWT({})
    .setProtectedHeader({ alg: "HS256" })
    .setSubject("local:account-123")
    .setIssuer(issuer)
    .setAudience(audience)
    .setIssuedAt()
    .setExpirationTime("10m")
    .sign(new TextEncoder().encode("abcdef0123456789abcdef0123456789"));
  await assert.rejects(
    () => authenticator.authenticate({ authorization: `Bearer ${token}` }),
    /invalid or expired/,
  );
});

test("local authenticator rejects missing bearer tokens", async () => {
  const authenticator = createLocalJwtAuthenticator({ secret, issuer, audience });
  await assert.rejects(() => authenticator.authenticate({}), /invalid or expired/);
});
