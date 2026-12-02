# Implementation Status

Last reviewed: 2026-12-02
Working branch: `feature/provider-neutral-session-adapter`
Latest verified commit: `ea1f620adc3539075b2bdb823eb83f7704d4ec65`

This document distinguishes implemented code from a deployable school system. A passing CI build is not a production-readiness approval.

## Implemented and covered by automated checks

- Provider-neutral authentication/session interfaces and secure token-storage adapter.
- School-scoped PostgreSQL schema, row-level security, and tenant/role checks.
- Offline attendance capture and synchronization foundations.
- Attendance review history is scoped to the signed-in staff member as well as school, class, and date.
- Fee invoice and manual payment records, idempotency, and balance guards.
- Local fee-payment history is scoped to the signed-in staff member through its matching sync-outbox actor record.
- Guardian-only verified-child access to fees, attendance, and published results.
- School announcements and class homework APIs and mobile screens.
- Teacher result entry, offline drafts, synchronization, review, and draft editing/publishing.
- Teacher result review exposes author identity only to staff; guardians receive no author ID.
- A teacher can edit/publish only their own draft. Other staff drafts and published results are read-only in the review screen.
- Class-specific subject options are filtered by active teaching assignments.
- School administrators can create academic years, terms within a year, classes within a year, and subjects through school-scoped API endpoints.
- Mobile administrator Academic Setup screen provides date-picker forms and authenticated creation for those four academic structures.
- Automated backend and mobile API tests cover academic setup reads, creation permissions, school scoping, and input validation; latest verification is still pending after the current changes.

## Latest verification

GitHub Actions run [46898169448](https://github.com/derrickgyamfi146-ui/lion-of-judah-school-connect./actions/runs/46898169448) completed successfully for all four jobs:

1. Flutter analysis and tests
2. Android debug APK build
3. PostgreSQL schema/security tests
4. Backend API checks

## Not yet production-ready

- `mobile/lib/main.dart` still launches the foundation preview; the authenticated workspace is not the default application entry point.
- No school-approved identity provider has been selected or configured.
- No production HTTPS API or continuously available PostgreSQL host has been provisioned.
- No production secrets, signing/release pipeline, backup destination, or tested restore process is configured.
- Real student data must not be entered until the school approves access policies, privacy handling, hosting, backups, and operational responsibilities.
- The current CI APK is a debug build, not a signed production release.

## Next implementation sequence

1. Complete a safe local-data lifecycle: account-scoped cache ownership, pending-work handling, explicit sign-out cleanup, and account-switch isolation.
2. Add academic structure editing/archiving, teacher assignments, timetable, and school calendar workflows.
3. Add controlled school-admin workflows for admissions, guardian verification, staff assignments, and account provisioning.
4. Select an identity provider with the school and implement its supported secure flow (browser-based authorization with PKCE if required); do not invent a password system or embed client secrets in the APK.
5. Configure a real API/database host only after explicit approval, then test deployment, backups, restore, revocation, and school acceptance.

## Release rule

Do not merge, deploy, publish a release APK, or load real student records without explicit approval and completion of the relevant security, operational, and school-acceptance checks.
