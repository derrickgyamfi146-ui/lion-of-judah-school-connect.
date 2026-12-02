# Implementation Status

Last reviewed: 2026-12-02
Working branch: `docs/refresh-implementation-status`
Base commit: `31887f22e7d251254d5ad914abcc20c826de7304`

This document distinguishes implemented code from a deployable school system. A passing CI build is not a production-readiness approval.

## Implemented foundations

- Provider-neutral authentication/session interfaces and secure token-storage adapter.
- School-scoped PostgreSQL schema, row-level security, and tenant/role checks.
- Offline attendance capture, queued synchronization foundations, attendance history by date, and local correction of pending records.
- Attendance review is scoped to the signed-in staff member, school, class, and date.
- Fee invoice and manual payment records, idempotency, balance guards, and actor-scoped local payment history.
- Guardian-only verified-child access to fees, attendance, and published results.
- Guardian link requests, school verification, parent-school contact requests, and replies.
- School announcements and class homework APIs and mobile screens.
- Teacher result entry, offline drafts, synchronization foundations, review, and draft editing/publishing.
- Result review exposes author identity only to staff. Teachers can edit/publish only their own drafts; other staff drafts and published results are read-only.
- Class-specific subject options are filtered by active teaching assignments.
- School administrators can create academic years, terms within a year, classes within a year, and subjects through school-scoped API endpoints.
- Mobile administrator Academic Setup screen supports date-picker forms and authenticated creation for those academic structures.
- Teacher assignment API and administrator screen support assigning active teachers to classes, subjects, and academic years.
- Local sign-out lifecycle checks pending/failed/conflicted work, asks for confirmation when work remains, clears downloaded school snapshots, and preserves queued drafts/outbox records.
- Repository security policy, Dependabot configuration, defensive HTTP response headers, and authenticated request rate limiting.

## Latest verified attendance-history change

PR #9 added a date selector to attendance review. Staff can select a past date, see an empty state when there are no records, refresh the selected date, and edit only attendance drafts that are still pending locally. Future dates are not selectable.

The merge is on `main`. Its CI run completed successfully for all four jobs:
- Flutter analysis and tests
- Android debug APK build
- PostgreSQL schema/security tests
- Backend API checks

## Next implementation sequence

1. Add timetable and school-calendar data models, school-scoped API permissions, administrator editing, and read-only staff/guardian views.
2. Add safe edit/archive workflows for academic years, terms, classes, subjects, and teacher assignments, with server-side checks preventing deletion of records already used by attendance, results, or fees.
3. Complete controlled school-admin workflows for admissions, guardian verification, staff assignments, and account provisioning.
4. Select an identity provider with the school and implement its supported secure flow (browser-based authorization with PKCE if required); do not invent a password system or embed client secrets in the APK.
5. Configure a real API/database host only after explicit approval, then test deployment, backups, restore, revocation, and school acceptance.

## Not yet production-ready

- `mobile/lib/main.dart` still launches the foundation preview; the authenticated workspace is not the default application entry point.
- No school-approved identity provider has been selected or configured.
- No production HTTPS API or continuously available PostgreSQL host has been provisioned.
- No production secrets, signing/release pipeline, backup destination, or tested restore process is configured.
- Real student data must not be entered until the school approves access policies, privacy handling, hosting, backups, and operational responsibilities.
- The current CI APK is a debug build, not a signed production release.
- Process-local API rate limiting is defense-in-depth only; a multi-instance production deployment needs shared gateway/proxy limits.

## Release rule

Do not deploy, publish a release APK, or load real student records without explicit school approval and completion of the relevant security, operational, and school-acceptance checks.
