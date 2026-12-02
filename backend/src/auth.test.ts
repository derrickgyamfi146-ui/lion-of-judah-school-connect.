import assert from "node:assert/strict";
import { test } from "node:test";
import { createJwtAuthenticator } from "./auth.js";

test("JWT authentication requires an HTTPS JWKS endpoint", () => {
  assert.throws(
    () => createJwtAuthenticator({
      jwksUrl: "http://identity.example.invalid/.well-known/jwks.json",
      issuer: "https://identity.example.invalid/",
      audience: "school-connect",
    }),
    /must use HTTPS/,
  );
});

test("JWT authentication requires an HTTPS issuer", () => {
  assert.throws(
    () => createJwtAuthenticator({
      jwksUrl: "https://identity.example.invalid/.well-known/jwks.json",
      issuer: "http://identity.example.invalid/",
      audience: "school-connect",
    }),
    /AUTH_ISSUER must use HTTPS/,
  );
});

test("JWT authentication rejects an empty audience", () => {
  assert.throws(
    () => createJwtAuthenticator({
      jwksUrl: "https://identity.example.invalid/.well-known/jwks.json",
      issuer: "https://identity.example.invalid/",
      audience: "",
    }),
    /AUTH_AUDIENCE must not be empty/,
  );
});

test("JWT authentication rejects a whitespace-only audience", () => {
  assert.throws(
    () => createJwtAuthenticator({
      jwksUrl: "https://identity.example.invalid/.well-known/jwks.json",
      issuer: "https://identity.example.invalid/",
      audience: "   ",
    }),
    /AUTH_AUDIENCE must not be empty/,
  );
});
