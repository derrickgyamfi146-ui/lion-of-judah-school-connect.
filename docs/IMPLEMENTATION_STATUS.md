# Implementation Status

Last reviewed: 2026-12-04
Working branch: `main`

This document distinguishes implemented code from a deployable school system. A passing CI build is not a production-readiness approval.

## Implemented foundations

- Provider-neutral authentication/session interfaces and secure token-storage adapter.
- School-scoped PostgreSQL schema, row-level security, and tenant/role checks.
- Offline attendance capture, queued synchronization foundations, attendance history by date, and local correction of pending records.
- Attendance review is scoped to the signed-in staff member, school, class, and date.
- Fee invoice and manual payment records, idempotency, balance guards, and actor-scoped local payment history.
- School administrators can issue fee invoices from Android using paginated active student records and active academic years/terms; amounts are sent as integer GHS pesewas through the authenticated API. Issuing invoices requires an online server connection and does not record or confirm a payment.
- School administrators can review the server payment ledger and reverse an incorrect manual payment in full with a required reason. The original payment and receipt remain unchanged; a separate reversal record, idempotency receipt, and audit event are stored. Invoice balances and subsequent payment limits use net paid amounts after reversals. This is a school-ledger correction only and does not issue a cash, bank, or Mobile Money refund.
- Guardian endpoints enforce verified-child access, and the parent mobile dashboard supports verified child selection, read-only fee invoices, attendance history, published results, announcements/homework, child-link requests and school contact. Parent voice notes and broader language/accessibility work remain future improvements.
- Guardian link requests, school verification, parent-school contact requests, and replies.
- School-admin student admissions create a matching dated class enrollment in the same database transaction whenever a class is selected. Unassigned admissions do not create an enrollment; attendance synchronization checks class enrollment against the attendance date.
- School announcements and class homework APIs and mobile screens, with separate admin/teacher publishing controls and no publishing controls for general staff.
- Teacher result entry, offline drafts, synchronization foundations, review, and draft editing/publishing.
- Result review exposes author identity only to staff. Teachers can edit/publish only their own drafts; other staff drafts and published results are read-only.
- Class-specific subject options are filtered by active teaching assignments.
- School administrators can create academic years, terms within a year, classes within a year, and subjects through school-scoped API endpoints.
- Mobile administrator Academic Setup screen supports date-picker forms and authenticated creation for those academic structures.
- Teacher assignment API and administrator screen support assigning active teachers to classes, subjects, and academic years. Administrators can archive or reactivate an assignment without deleting it; historical attendance and results remain intact.
- School administrators can archive or reactivate academic years, terms, classes and subjects from Academic Setup. State changes are school-scoped and audited; active students/teacher assignments block unsafe class or subject archiving, active child terms/classes block academic-year archiving, and historical attendance/results/fees remain intact. New terms/classes cannot be created and existing terms/classes cannot be reactivated while their academic year is archived.
- Local sign-out lifecycle checks pending/failed/conflicted work, asks for confirmation when work remains, clears downloaded school snapshots, and preserves queued drafts/outbox records.
- Encrypted offline student-registration drafts, actor/school isolation, draft review and search, and online submission with stable operation IDs. The API stores each successful admission receipt in the same transaction as the student, dated class enrollment and audit event, so retries return the original student instead of creating a duplicate. A draft is marked accepted on the phone only after the API confirms success; its encrypted local copy is retained.
- Authenticated workspace keeps permitted administrator tools visible even when no class roster is cached; general staff, platform-owner, and not-yet-enabled student roles do not receive the teacher/administrator workspace.
- School administrator dashboard shows class and student counts from the signed-in school's local cache, clearly labels them as cached phone records, and avoids presenting partial offline data as official school totals.
- Repository security policy, Dependabot configuration, defensive HTTP response headers, and authenticated request rate limiting.
- Encrypted PostgreSQL backup and guarded restore scripts. CI creates an encrypted backup from synthetic PostgreSQL data, restores it to a separate empty database, and verifies a row; production backup scheduling, off-site storage and school recovery-key custody are still not configured.
- Connectivity-aware foreground sync retry for already-saved attendance (teacher/school-admin) and fee payments (school-admin). Retry begins only after a verified session is restored or the user signs in, and also runs after connectivity returns or the app resumes. Failures leave work pending; admission drafts remain manual-submit only.
- An explicit `PendingWorkSyncPolicy` now guards automatic foreground retries: only teachers and school administrators may trigger attendance retry, and only school administrators may trigger fee-payment retry. Unit tests cover every defined school role; server authorization remains authoritative.
- An optional Cloudflare Workers entry point and Hyperdrive PostgreSQL adapter have passed CI type-checking, synthetic transaction/identity tests and a Wrangler dry-run bundle. The adapter preserves the existing `school_app_api` role and request-scoped `app.user_id`; it is not deployed and the existing Node/Docker service remains the current backend path.
- A no-fixed-monthly-cost hosting evaluation is documented for Cloudflare Workers Free + Neon Free. This is only a candidate: the 10 ms Worker CPU ceiling and Neon free-tier storage, compute, transfer and restore limits need workload profiling and owner approval before even a synthetic deployment.
- The isolated SQLCipher proof-of-concept has expanded to 18 passing Android-emulator tests: full v16 schema export, three-row synthetic comparisons in five critical tables, a two-connection WAL-sidecar check, key-storage tests and simulated crash/key-loss recovery. This remains a test-only proof; it does not switch production SQLite to SQLCipher or close the physical-device, live-migration or school-approved key-recovery gates.

## Latest verified attendance-history change

PR #9 added a date selector to attendance review. Staff can select a past date, see an empty state when there are no records, refresh the selected date, and edit only attendance drafts that are still pending locally. Future dates are not selectable.

The merge is on `main`. Its CI run completed successfully for all four jobs:
- Flutter analysis and tests
- Android debug APK build
- PostgreSQL schema/security tests
- Backend API checks

## Latest implementation work (4 December 2026)

- The Firebase email/password adapter is wired into the Android app. It initializes only when a valid HTTPS `SCHOOL_API_BASE_URL` is supplied; without that build setting the app shows the honest paper-first office setup screen.
- The authenticated workspace now keeps permitted admin tools visible when the class cache is empty or unavailable.
- Sign-in wording now matches the Firebase email-only flow, and the email validator is corrected.
- General staff, platform-owner and not-yet-enabled student roles are kept out of the teacher/administrator roster workspace. Announcement and homework publishing controls are separated; server-side authorization remains mandatory.
- Added a role-restricted administrator overview showing cached class and student counts with a clear warning that offline cache totals may be incomplete.

## Next implementation sequence

1. Complete controlled school-admin workflows for admissions, guardian verification, staff assignments, and account provisioning.
2. Finish parent-facing accessibility and communication improvements, including Twi/English parent guidance and voice-note workflows, then test every role against the deployed service.
3. Prepare the live service configuration: Firebase issuer/JWKS/audience, server secrets, backups, restore and revocation checks. The owner has already authorised the project; record the owner-designated administrator and operational settings as part of rollout rather than treating development as blocked.

## Not yet production-ready

- Without a build-time HTTPS `SCHOOL_API_BASE_URL`, `mobile/lib/main.dart` opens the paper-first office setup screen. With a valid URL, it initializes Firebase and opens the authenticated sign-in/workspace flow; the school service is still required for real access.
- Firebase Authentication email/password is the selected and wired identity integration, and Firebase Android client configuration is present. The Email/Password method still needs to be verified/enabled in the Firebase Console, and approved staff accounts must be provisioned.
- No production HTTPS API or continuously available PostgreSQL host has been provisioned.
- No production API/database secrets, permanent Android signing secrets, or off-site backup destination are configured. The synthetic encrypted backup/restore round-trip is tested in CI, but a production backup schedule, separately protected school recovery key, and real-host restore rehearsal are not configured. The signed test/production workflows are implemented but require the school-owned signing key and release-gate configuration before use.
- Development permission has been given by the school owner. Before loading real student data, configure the owner-designated school administrator, role assignments, approved hosting, backup/restore responsibilities, and the agreed privacy and retention settings. These are rollout configuration tasks, not a request for another general development permission.
- The current CI APK is a debug build, not a signed production release. The optional Cloudflare Worker is also only an evaluated adapter: no Cloudflare account, Hyperdrive binding, Neon database, DNS, runtime secrets or deployment has been created. Whole-device SQLite encryption is still not implemented in production; the version-16 local cache/outbox remains plaintext except the separately AES-GCM-encrypted student-registration draft payloads.
- Process-local API rate limiting is defense-in-depth only; a multi-instance production deployment needs shared gateway/proxy limits. The optional Worker path also requires shared edge-level rate limiting before any school pilot.

## Release rule

Do not deploy or load real student records until the live service, account permissions, backup/restore process, and school acceptance checks are actually configured and tested. The owner's project permission is already recorded; do not ask for it again.
