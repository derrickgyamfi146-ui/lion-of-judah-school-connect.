# Implementation Status

Last reviewed: 2026-12-03
Working branch: `main`

This document distinguishes implemented code from a deployable school system. A passing CI build is not a production-readiness approval.

## Implemented foundations

- Provider-neutral authentication/session interfaces and secure token-storage adapter.
- School-scoped PostgreSQL schema, row-level security, and tenant/role checks.
- Offline attendance capture, queued synchronization foundations, attendance history by date, and local correction of pending records.
- Attendance review is scoped to the signed-in staff member, school, class, and date.
- Fee invoice and manual payment records, idempotency, balance guards, and actor-scoped local payment history.
- Guardian endpoints enforce verified-child access, and the parent mobile dashboard supports verified child selection, read-only fee invoices, attendance history, published results, announcements/homework, child-link requests and school contact. Parent voice notes and broader language/accessibility work remain future improvements.
- Guardian link requests, school verification, parent-school contact requests, and replies.
- School announcements and class homework APIs and mobile screens, with separate admin/teacher publishing controls and no publishing controls for general staff.
- Teacher result entry, offline drafts, synchronization foundations, review, and draft editing/publishing.
- Result review exposes author identity only to staff. Teachers can edit/publish only their own drafts; other staff drafts and published results are read-only.
- Class-specific subject options are filtered by active teaching assignments.
- School administrators can create academic years, terms within a year, classes within a year, and subjects through school-scoped API endpoints.
- Mobile administrator Academic Setup screen supports date-picker forms and authenticated creation for those academic structures.
- Teacher assignment API and administrator screen support assigning active teachers to classes, subjects, and academic years.
- Local sign-out lifecycle checks pending/failed/conflicted work, asks for confirmation when work remains, clears downloaded school snapshots, and preserves queued drafts/outbox records.
- Encrypted offline student-registration drafts, actor/school isolation, draft review details, and search by student name or admission number.
- Authenticated workspace keeps permitted administrator tools visible even when no class roster is cached; general staff, platform-owner, and not-yet-enabled student roles do not receive the teacher/administrator workspace.
- Repository security policy, Dependabot configuration, defensive HTTP response headers, and authenticated request rate limiting.

## Latest verified attendance-history change

PR #9 added a date selector to attendance review. Staff can select a past date, see an empty state when there are no records, refresh the selected date, and edit only attendance drafts that are still pending locally. Future dates are not selectable.

The merge is on `main`. Its CI run completed successfully for all four jobs:
- Flutter analysis and tests
- Android debug APK build
- PostgreSQL schema/security tests
- Backend API checks

## Latest implementation work (3 December 2026)

- The Firebase email/password adapter is wired into the Android app. It initializes only when a valid HTTPS `SCHOOL_API_BASE_URL` is supplied; without that build setting the app shows the honest paper-first office setup screen.
- The authenticated workspace now keeps permitted admin tools visible when the class cache is empty or unavailable.
- Sign-in wording now matches the Firebase email-only flow, and the email validator is corrected.
- General staff, platform-owner and not-yet-enabled student roles are kept out of the teacher/administrator roster workspace. Announcement and homework publishing controls are separated; server-side authorization remains mandatory.

## Next implementation sequence

1. Finish a role-aware school administrator dashboard with accurate counts/statuses drawn only from the signed-in user's authorized cache.
2. Complete safe edit/archive workflows for academic years, terms, classes, subjects, and teacher assignments, with server-side checks preventing deletion of records already used by attendance, results, or fees.
3. Complete controlled school-admin workflows for admissions, guardian verification, staff assignments, and account provisioning.
4. Deploy the HTTPS API/database only after school approval; configure Firebase issuer/JWKS/audience, server secrets, backups, restore and revocation checks.
5. Complete parent-facing attendance/results/homework/contact screens and test all roles against the deployed service.

## Not yet production-ready

- Without a build-time HTTPS `SCHOOL_API_BASE_URL`, `mobile/lib/main.dart` opens the paper-first office setup screen. With a valid URL, it initializes Firebase and opens the authenticated sign-in/workspace flow; the school service is still required for real access.
- Firebase Authentication email/password is the selected and wired identity integration, and Firebase Android client configuration is present. The Email/Password method still needs to be verified/enabled in the Firebase Console, and approved staff accounts must be provisioned.
- No production HTTPS API or continuously available PostgreSQL host has been provisioned.
- No production secrets, signing/release pipeline, backup destination, or tested restore process is configured.
- Real student data must not be entered until the school approves access policies, privacy handling, hosting, backups, and operational responsibilities.
- The current CI APK is a debug build, not a signed production release.
- Process-local API rate limiting is defense-in-depth only; a multi-instance production deployment needs shared gateway/proxy limits.

## Release rule

Do not deploy, publish a release APK, or load real student records without explicit school approval and completion of the relevant security, operational, and school-acceptance checks.
