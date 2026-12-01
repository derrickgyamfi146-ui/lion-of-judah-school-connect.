# Complete Project Specification

## Product
Lion of Judah School Connect — Android-first school management platform for Lion of Judah International School, Ghana. Responsive web administration dashboard is a later phase.

## Roles
- Platform owner: manages platform-level school tenants and technical configuration.
- School administrator: manages only their own school's records, accounts, academic setup, fees and reports.
- Teacher/staff: sees assigned classes and subjects; records attendance, marks, homework and class communications.
- Parent/guardian: sees only children verified and linked by the school.
- Student: optional limited access; student phone ownership is never required.

All permissions must be enforced by the backend/database, not merely by hiding screens.

## Modules
1. School setup: branding, academic years, terms, classes, streams, subjects, timetables and calendar.
2. Student records: admissions, profiles, guardian relationships, promotion history and CSV import/export.
3. Teacher/staff: profiles, class/subject assignments, staff attendance and later leave/payroll records.
4. Attendance: class registers, reasons, offline capture, duplicate prevention and parent alerts after reconnection.
5. Academics: assessments, exams, configurable grading, marks, report cards and historical results.
6. Fees: fee structures, invoices, balances, discounts, scholarships, manual payment entries and receipts.
7. Parent communication: announcements, messages, voice notes and audio playback.
8. Homework: assignments, resources, due dates and teacher feedback.
9. Notifications: in-app notifications as baseline; push only if a suitable free service remains available.
10. Optional student access: own learning materials and own results only.

## Parent experience
Simple dashboard with large actions: My Child, Attendance, Results, School Fees and Contact School. English and Twi interface. Human-verify important translations. Support multiple children per parent account. Basic-phone parents need non-app alternatives; SMS is not included in the guaranteed-free baseline because gateway/carrier messages cost money.

## Offline-first behaviour
- Cache only data the signed-in user is authorized to see.
- Store downloaded records and unsent changes locally.
- Attendance, marks drafts, homework preparation and message composition can be queued offline.
- Every mutation has a unique operation ID, actor, timestamp and sync state.
- Server rechecks authorization during synchronization.
- Do not silently overwrite conflicts; sensitive conflicts require resolution.
- Financial operations must be idempotent and audited.
- Logout/device revocation must clear sensitive local cache.

## Zero-mandatory-subscription policy
No AI API, paid SMS, paid translation/speech, paid analytics, payment gateway or expiring trial is essential to core operations. Optional paid services remain disabled unless explicitly approved. Do not promise unlimited free remote hosting: hardware, electricity, internet and data transfer have real costs.

## Delivery phases
1. Foundation, app shell, role model, local database and sync contracts.
2. Authentication, school setup, staff and parent accounts.
3. Student, guardian, staff, class and subject records.
4. Attendance, assessments, report cards and announcements.
5. Messages, voice notes and language support.
6. Fee structures, manual payment records, receipts and audit.
7. Offline/online, security, backup/restore, scale and school acceptance tests.
8. Later: web dashboard and optional integrations.

## Acceptance criteria
- Teacher cannot read or change administration-only data.
- Parent cannot access an unlinked student by changing a URL or API request.
- Schools cannot access one another's records.
- Offline attendance survives app closure and device restart.
- Reconnection syncs queued records exactly once.
- Failed sync is visible and retryable.
- App upgrade preserves app identity and local data.
- Backup restoration is tested before real data is used.
- Core features work without AI or paid APIs.
