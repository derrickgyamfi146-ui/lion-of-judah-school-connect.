# Free and Long-Term Architecture Audit

Date: 2026-12-03
Status: preliminary engineering assessment; no production service deployed.

## Non-negotiable project requirements

- No paid hosting, subscription, payment card, or recurring bill.
- Avoid trial services, free services that expire after a short period, and services that sleep after inactivity.
- Keep the Android app offline-first.
- Preserve school data independently of any one cloud provider.
- Never load real student data until authentication, authorization, backup, restore, and device-loss controls are tested.

"Everlasting" cannot be guaranteed for any hosted provider. The engineering goal is to avoid expiry-based hosting, avoid billing dependencies, keep portable exports, and make migration possible if a provider changes its free plan.

## What the repository currently contains

- Flutter Android client with SQLite local persistence and offline operation queues.
- Firebase Authentication email/password client adapter and Android Firebase configuration.
- A separate Node.js/TypeScript trusted API.
- PostgreSQL schema and migrations with school tenancy, role checks, row-level security, guardian verification, attendance, results, and fee records.
- API code expects a real HTTPS API URL and server-side database/authentication configuration.
- No production API host, PostgreSQL database, production secrets, backup destination, or tested restore process is configured.
- Firebase Authentication is currently an identity provider only. It is not the shared school-record database.
- The mobile client does not contain a Firestore SDK or Firestore data layer at this point.

## Main finding

The existing backend is intentionally designed around a trusted server. The server verifies identity tokens, resolves the account, establishes a restricted PostgreSQL role, and relies on database row-level security. Some important rules are enforced inside PostgreSQL transactions and triggers.

Examples include:
- Teachers can access only assigned classes/subjects.
- Guardians can access only children whose relationship has been verified by school staff.
- Fee payments are append-only and a database trigger serializes payments against an invoice and rejects overpayment.
- Offline operations are checked again by the trusted server when synchronized.

A direct mobile-to-Firestore design would be a substantial architecture change, not a setting that can simply be switched on. Firestore Security Rules, data layout, account provisioning, guardian verification, teacher assignments, audit trails, offline synchronization, and financial invariants would all need to be designed and tested again.

## Candidate no-monthly-bill cloud design to investigate

Firebase Spark with Firebase Authentication and Cloud Firestore is the only currently identified candidate worth a careful feasibility prototype for shared online records without running a separate always-on API server.

Important limits:
- Spark has fixed quotas. Exceeding a quota can make the affected product unavailable until its quota period resets.
- Firestore's free quota is limited; this is not unlimited school hosting.
- Managed Firestore backup and point-in-time recovery features require billing and therefore are excluded.
- Cloud Functions and Cloud Run are not available as a no-billing backend on Spark. Do not design a required workflow around them.
- A free plan is not a promise that the provider will keep the same limits or offer the product free forever.

This candidate must not be selected for production until a proof of concept demonstrates that Firestore Security Rules can safely enforce every required role and record boundary without trusted paid server code.

## Critical proof-of-concept checks

1. Authentication and account provisioning: only school-approved accounts; no public sign-up; client cannot assign its own role or school.
2. Tenant isolation: no account can read or write another school's records.
3. Teacher scope: teacher access is restricted to assigned classes, subjects, and academic years.
4. Guardian scope: a pending link grants no access; only a school-admin-verified guardian link grants access to the linked learner.
5. Student and staff privacy: each role sees only the minimum necessary fields.
6. Attendance sync: retries are idempotent; duplicate and conflicting operations are visible; server timestamps and audit events are preserved.
7. Results: draft entry, correction, and publication are separately permissioned; guardians only see published results for verified children.
8. Fees: concurrent payments cannot exceed the invoice balance; receipts cannot be edited or duplicated; no client can forge the receiver or payment record.
9. Account suspension and lost devices: establish what happens to cached data while a device is offline and how access is revoked when it reconnects.
10. Backup and restore: create an encrypted export that school administrators can keep outside the provider; restore it into a clean test project and verify record counts and relationships.
11. Quotas: estimate expected reads, writes, storage, and data transfer for the school's population; test clear user-facing behaviour when a quota is reached.
12. Provider exit: prove that all school records and attachments can be exported in a documented, portable format.

## Backup reality under a strict zero-billing rule

Without paid managed backups or a trusted always-running server, automated server-side backup cannot be assumed. A possible no-billing fallback is an authorized school-admin export to encrypted school-controlled storage, with a documented schedule and periodic restore test. This is not equivalent to automated managed backups and requires an assigned person and a safe second copy. Do not call the system production-ready until the school can actually carry out this procedure.

The Android SQLite database is an offline working copy, not the sole authoritative school database and not a complete substitute for independent backups.

## Decision for now

- Do not deploy the existing PostgreSQL backend to a temporary host.
- Do not add a billing account or payment card.
- Do not change the production app architecture yet.
- Keep the existing PostgreSQL implementation as a security reference while building a separate synthetic-data Firestore feasibility prototype.
- The prototype must use fake test records only and must never connect to real student data.
- If the Firestore design cannot meet all security and recovery checks within Spark, stop and keep the app offline-first until the school can provide a permanent host or operating budget.

## Production release gates

No real school data until all of the following are true:
- chosen host is not a trial or expiry-based service;
- cost and quota behaviour are documented and accepted;
- every role and cross-school access test passes;
- guardian verification and account provisioning are controlled by the school;
- fee and results integrity tests pass;
- encrypted export and successful restore are demonstrated;
- device-loss and account-revocation behaviour is documented;
- signed Android release key is backed up securely and update-over-install is tested;
- school operational owner knows who will perform backups and handle outages.

A passing GitHub Actions build is a code-quality check, not proof that a live school service exists.
