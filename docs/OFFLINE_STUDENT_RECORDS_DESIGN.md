# Office Student Records: Offline-First Implementation Plan

## Goal

Allow an authorized school office worker to enter student records from paper registers, including when the phone is temporarily offline, without requiring teachers to change their current paper process.

## Current code assessment

- The app has an API-backed student admission screen at `mobile/lib/school/student_admissions_screen.dart`.
- The local SQLite database currently caches authorized student/class snapshots and offline attendance, fee, and result work.
- The app startup still requires a configured HTTPS school API before it opens the authenticated workspace.
- The current SQLite setup does not provide database encryption at rest.
- There is no school-approved staff account, live school API deployment, or authorization to import real student records.

Therefore, the existing admission form is not an offline office-registration workflow. Do not describe it as one.

## Required safe design before real student data is stored offline

1. **Protect local data at rest.** Select and test an actively maintained encrypted SQLite solution or an equivalent platform-backed encrypted store. Keep encryption keys in Android Keystore-backed secure storage. Do not store the database key in source code, app preferences, or alongside the database.
2. **Migrate safely.** Provide a tested migration path for existing app installations. Never silently delete an existing database or pretend old unencrypted records have been encrypted.
3. **Separate drafts from approved records.** A new student entered offline is a local pending draft, not an official school student record. It must have a visible pending state and must not appear in parent access, results, attendance, or fee ledgers until accepted by the server.
4. **Track accountability.** Record the signed-in staff account, device creation time, and later server acceptance/rejection. Server-side authorization must be checked again at sync.
5. **Prevent duplicates.** Validate admission numbers within the school, detect conflicts during synchronization, and require an authorized person to resolve them rather than overwriting another record.
6. **Minimize personal information.** Start with only the minimum fields management approves, such as school-issued admission number, learner name, and class. Do not collect dates of birth, medical details, photos, or guardian details unless a defined school purpose requires them.
7. **Handle shared phones.** Require individual accounts, screen locking, account-scoped drafts, secure sign-out behavior, and a clear process for a lost phone. Do not allow one staff member to see another person's unsent records by default.
8. **Keep paper as authority during pilot.** The school's paper register remains the source of truth until management formally approves the digital register. Record who transcribed each paper entry and when.

## Proposed user flow

1. Office worker signs in using an account approved by school management.
2. Opens **Student registration**.
3. Enters only approved fields and reviews the information.
4. If online, the app submits it to the school service.
5. If offline, the app saves an encrypted local draft marked **Waiting to sync**.
6. When connected, the app submits the draft using a unique operation ID.
7. The server validates the staff role, school, required fields, and duplicate admission number.
8. The app shows **Accepted** or **Needs review**. It never silently discards a rejected or conflicting draft.

## Release gate

Do not enable offline storage of real student registration data until:
- School management approves the pilot and the fields to collect.
- The encrypted storage approach and upgrade migration are tested.
- Staff identity and school-scoped authorization are working.
- Sync conflict, retry, sign-out, and lost-device behavior are tested.
- A backup, recovery, retention, and correction process is agreed.

Until those conditions are met, use fictional records for demonstrations and keep real records on the school's existing paper registers.
