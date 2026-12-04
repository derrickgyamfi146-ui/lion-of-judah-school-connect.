# Hosting evaluation — 4 December 2026

**Status: evaluation only. No provider has been connected, no database has been created, and no production secret or real school data has been entered.**

## Decision summary

The most promising no-fixed-monthly-cost candidate to test is:

- **API runtime:** Cloudflare Workers Free.
- **PostgreSQL:** Neon Free.
- **Database connection:** Cloudflare Hyperdrive using the existing `pg` driver.
- **Application protocol:** retain the existing HTTPS REST API and Firebase ID-token authentication.

This is a candidate for a controlled synthetic-data pilot, not a production-hosting approval. It is not an unlimited or permanent-free guarantee. A school with a very large student population may outgrow the Free quotas, and any exceeded quota may interrupt service or require an upgrade.

## Why this combination is worth testing

The existing backend uses Node.js HTTP, TypeScript, `jose` for JWT verification, and `pg` 8.23.1. Cloudflare documents an adapter named `httpServerHandler` for running Node.js HTTP servers inside a Worker. Cloudflare Hyperdrive supports PostgreSQL and the `pg` driver; its documented minimum `pg` version is 8.16.3, so the current driver version meets that requirement.

Official documentation:
- Cloudflare Node.js HTTP integration: https://developers.cloudflare.com/workers/runtime-apis/nodejs/http/
- Cloudflare Hyperdrive and PostgreSQL: https://developers.cloudflare.com/hyperdrive/examples/connect-to-postgres/
- Cloudflare integration with Neon: https://developers.cloudflare.com/workers/databases/third-party-integrations/neon/
- Neon Free quotas: https://neon.com/docs/introduction/pro-plan-and-free-plan

## Free-tier constraints that matter

### Cloudflare Workers Free

The published Free allowance currently includes 100,000 requests per day, 10 milliseconds of CPU per HTTP request and 128 MB of memory. The 10 ms CPU budget is the biggest risk for this API: Cloudflare says authentication and larger-payload parsing workloads can commonly use 10–20 ms. The API validates Firebase JWTs and parses attendance/payment payloads, so it must be profiled before this runtime is accepted. A request that repeatedly exceeds the CPU budget can be terminated.

### Neon Free

The published Free allowance currently includes 100 compute-hours per project per month, 1 GB of database storage per project and 5 GB of public network transfer per project per month. Compute scales to zero after five minutes of inactivity. The published instant-restore history is limited to six hours and one GB of change history, and the plan lists one manual snapshot.

These limits are useful for evaluation and a small pilot, but they are not enough to promise continuous access or durable school-grade backup for a large school. The app must handle the database waking from idle, temporary connection failures and quota exhaustion without losing local pending work.

### Backups and recovery

The repository now has encrypted PostgreSQL backup and guarded restore tooling, and CI verifies a synthetic backup/restore round-trip. That does **not** mean production backups are configured. A separate backup destination, school-controlled recovery-key custody, schedule, retention rules and a real restore rehearsal remain mandatory. Neon’s short instant-restore window is not a substitute for an independent backup.

## Required technical changes before even a synthetic deployment

1. Add a separate Worker entry point while retaining the existing Node/Docker entry point. Do not replace or break the current server.
2. Add a Hyperdrive-compatible database adapter. Cloudflare’s documented pattern uses a new `pg.Client` for each Worker request while Hyperdrive handles the underlying connection pool. Preserve the current transaction boundary, `SET LOCAL ROLE school_app_api`, identity resolution and row-level security context.
3. Keep the database credential restricted to the `school_app_api` runtime role. The schema-owner/migration credential and initial-admin bootstrap secret must never be bound to the Worker.
4. Configure only the Firebase JWT JWKS URL, issuer and audience as protected runtime settings. Do not place credentials, tokens or database URLs in source control or APK build arguments.
5. Add an edge-level shared rate limit. The current API limiter is process/isolate-local and cannot enforce a reliable global limit across multiple Worker isolates.
6. Run synthetic-data tests for sign-in, tenant isolation, guardian-child scope, role restrictions, idempotent attendance/payment submission, database wake-up, concurrent writes, 200-operation attendance payloads, error handling and database readiness.
7. Profile the heaviest API calls against the 10 ms CPU limit. If valid school workloads exceed that limit, reject Workers Free for this use rather than accepting recurring failures.
8. Measure database storage and egress against an anonymized capacity model before a pilot. Do not upload a real student roster merely to estimate size.

## Approval and release gates

No provider account, Hyperdrive connection, database, DNS record, billing method, production secret or public deployment has been created by this evaluation.

Before a synthetic deployment, the project owner must approve the provider combination, service region, operational owner and recovery procedure. If setup asks to add a payment card, activate billing or accept a paid plan, stop and do not proceed under the no-paid-services requirement.

Before real school data:
- complete whole-device SQLite encryption and a safe upgrade/recovery process;
- prove backup restoration with the independently stored recovery key;
- configure and test production account provisioning and revocation;
- agree data retention, deletion, privacy, incident response and operator responsibilities with the school;
- complete physical Android device and app-upgrade testing;
- set the release-gate variables only after the corresponding evidence exists.

The signed-release workflow must continue to fail closed while local-database encryption, backup/restore and school data approval are not verified.

## Alternatives not selected

A free service that sleeps or has a short database expiry is not acceptable as the only source of truth for school records. Keep the school computer as an office/backup device only; the school has unreliable electricity and unknown internet availability, so it must not be the sole remote server.

## Current status

This evaluation does not make the app live. The current APK remains a debug build, the shared API/database are not deployed, Firebase Email/Password still needs console verification and school-admin provisioning, and no permanent Android release-signing key is configured.
