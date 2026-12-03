# Firebase Spark / Firestore Feasibility Spike

Date: 2026-12-03
Status: design spike only; no Firestore database or production rules deployed.

## Purpose

Test whether this project can provide shared school records without a paid API server, while preserving the security and data integrity already designed into the PostgreSQL backend.

This is not a production architecture decision. It is not permission to use real student data.

## Repository facts verified for this spike

- The Flutter app currently depends on `firebase_core` and `firebase_auth`, but not `cloud_firestore`.
- `main.dart` still requires a configured HTTPS `SCHOOL_API_BASE_URL` before it opens the authenticated workspace.
- The current trusted API is Node.js/TypeScript and uses PostgreSQL.
- The PostgreSQL model uses school-scoped memberships and row-level security.
- The API resolves the account from a verified identity token; clients cannot choose their own user ID.
- Guardian-to-student links remain pending until school staff verify them.
- Teachers are restricted by active teaching assignments.
- Fee payments are append-only, idempotent, and protected by a database trigger that locks an invoice and rejects overpayment, including concurrent attempts.
- The app has offline SQLite storage and an outbox, but its shared sync flow expects the trusted API.

## Important conclusion

A direct Firestore client is not a drop-in replacement for the current API. Firestore Security Rules become the main security boundary if there is no trusted server. Every document path, read, create, update, delete, query, and multi-document transaction must be designed around rules that can independently verify the caller.

A feature is not considered secure merely because the Flutter interface hides a button.

## Proposed document layout for a disposable prototype

Use a single school namespace even though the first deployment is intended for one school:

- `schools/{schoolId}`
- `schools/{schoolId}/members/{uid}`
- `schools/{schoolId}/academicYears/{yearId}`
- `schools/{schoolId}/terms/{termId}`
- `schools/{schoolId}/classes/{classId}`
- `schools/{schoolId}/subjects/{subjectId}`
- `schools/{schoolId}/students/{studentId}`
- `schools/{schoolId}/assignments/{assignmentId}`
- `schools/{schoolId}/guardianLinks/{linkId}`
- `schools/{schoolId}/attendance/{attendanceId}`
- `schools/{schoolId}/results/{resultId}`
- `schools/{schoolId}/invoices/{invoiceId}`
- `schools/{schoolId}/payments/{paymentId}`
- `schools/{schoolId}/auditEvents/{eventId}`

Do not put all student personal information in a broadly readable document. Separate minimum directory fields from restricted personal/financial fields where the rules need different access.

## Identity and role bootstrap

Firebase Authentication proves who signed in; it does not prove that the person is a school administrator, teacher, or guardian.

For a no-server design, the prototype must prove a safe one-time administrator bootstrap process. The first administrator must be provisioned out-of-band by the project owner, not by an open sign-up screen or a client-created role field.

After bootstrap:
- only an existing active school administrator can invite or activate school members;
- users cannot write their own role, active status, school ID, or verified status;
- public account creation must not create a school membership;
- suspended/revoked membership must deny new reads and writes after rules are re-evaluated;
- account recovery and lost-device behaviour must be documented.

If safe bootstrap cannot be demonstrated without a trusted admin service, this architecture fails the zero-server test.

## Required authorization matrix

| Action | School admin | Teacher | Guardian |
|---|---:|---:|---:|
| Manage memberships/roles | Yes | No | No |
| Create or edit student master record | Yes | No | No |
| Read student records | School scope | Assigned class only | Verified child only |
| Manage teaching assignments | Yes | No | No |
| Verify guardian-child link | Yes | No | No |
| Submit attendance | Yes | Assigned class only | No |
| Read attendance | School scope | Assigned class only | Verified child only |
| Enter marks | Yes / delegated policy | Assigned subject only | No |
| Publish results | Explicit admin permission | No by default | No |
| Read published results | School scope | Assigned scope | Verified child only |
| Create invoices / record cash entries | Yes | No | No |
| Read fee records | School scope | No | Verified child only |

Rules must validate both the caller and the referenced documents. A client-supplied `schoolId`, `studentId`, `classId`, role, or guardian UID is never proof of permission.

## Student privacy boundary

Firestore Security Rules cannot redact individual fields from a document returned to a reader. A guardian or teacher who can read a student document can read every field in that document. Therefore the prototype separates data into two collections:

- `students/{studentId}`: only `displayName`, `classId`, and `studentStatus`; readable by administrators, the assigned teacher scope, and a verified guardian.
- `studentPrivate/{studentId}`: legal name, date of birth, guardian name and phone, home address, and admission number; readable and writable only by an active school administrator.

The shared directory write rule rejects private contact/identity fields. Automated emulator tests verify that a guardian or teacher cannot read the private collection and that private fields cannot be added to the shared directory. This is a prototype schema boundary, not a substitute for a full privacy review. Do not store medical notes or other highly sensitive information in either collection without a separately reviewed data model and access policy.

## Critical data-integrity risks

### Guardian verification

A pending link must reveal no student record or result. Only a school administrator can move a link to verified, and the verified actor and server timestamp must be recorded. A guardian must not be able to update their own link status or create an equivalent verified link.

### Teacher assignment

A teacher must not be able to create or update an assignment for themselves. Every attendance or mark write must check a current active assignment for the exact class, subject, and academic year.

### Fees

The PostgreSQL implementation currently relies on a database trigger and row lock to prevent concurrent overpayment. Firestore has no equivalent SQL trigger or general server transaction authority when the client is untrusted.

The prototype must demonstrate that a malicious modified client cannot:
- increase an invoice's paid amount without a matching payment;
- create a payment larger than the remaining balance;
- replay an operation to create a second receipt;
- edit or delete a posted payment;
- race two devices to overpay one invoice;
- change the student, school, or invoice referenced by an existing payment.

If the Firestore Rules and transaction model cannot prove all of these properties, fee posting must remain disabled in the Spark-only design. We must not weaken the existing financial protections to claim feature parity.

### Results

Draft marks, corrections, and publication must be separate states. Guardians may read only published results for verified children. A teacher cannot publish results by editing a status field unless a tested permission explicitly allows it.

### Offline access and revocation

Firestore's offline cache is not a security boundary. The prototype must assess shared-phone behaviour, sign-out, account switching, revoked membership, and data already cached while offline. We must not promise immediate removal of data from a device that is disconnected.

## Test plan (synthetic records only)

Use the Firebase Emulator Suite in CI or a disposable local test environment. No real student or parent records, no production Firebase project, and no billing account.

1. Unauthenticated read and write are denied.
2. A signed-in user without membership cannot read school records.
3. A parent cannot read another parent's child by guessing document IDs.
4. A pending guardian link grants no access.
5. A guardian cannot verify their own link.
6. A teacher cannot read or write outside active class/subject assignments.
7. A teacher cannot assign themselves to a class.
8. A user cannot change their own role, school, or membership status.
9. School A cannot read or write School B documents.
10. Only authorized staff can create attendance, and duplicate operation IDs do not duplicate records.
11. A parent can read only published results for a verified child.
12. A parent cannot read fee records for another child.
13. Fee tests cover concurrent writes, duplicate retries, overpayment, tampering, and immutable posted payments.
14. Revoked memberships are denied on the next online rule evaluation.
15. Every sensitive mutation has a traceable audit event.
16. Export and restore preserve document relationships and counts.

The prototype must include automated positive and negative tests. A rules file without tests is not accepted.

## Backup and provider-exit requirement

Spark-only cannot rely on paid managed Firestore backup or point-in-time recovery. Before production, demonstrate a school-admin-controlled encrypted export to storage independent of Firebase and a successful restore into a clean disposable project. The export must include all collections, relationships, and required metadata, not only currently visible screen data.

A manual export is not the same as automatic backup. A named school operator, backup schedule, second safe copy, and restore drill would be required. If that operational process cannot be maintained, do not put the school's authoritative records on this design.

## Decision gates

Do not add Firestore to the production Flutter app until:

- the admin bootstrap is safe without a paid trusted server;
- every authorization test above passes in the emulator;
- the fee invariants are proven or fee posting is explicitly excluded;
- offline cache and revocation limits are documented;
- encrypted export and restore are demonstrated;
- Spark quota limits are acceptable for the expected school population;
- a migration/export path exists if Firebase changes its free plan.

If any critical gate fails, keep the current PostgreSQL/API design as the security reference and leave the shared service undeployed. Do not use a trial host or paid service to hide the gap.

## Current result

**Not yet proven.** The spike branch contains a Firestore rules prototype and emulator tests, but no Firestore database has been created, no production Firestore client has been added, and no real school records have been entered. The test workflow must complete successfully before the rules can be treated as passing.


## Prototype slice added (3 December 2026)

The spike branch now contains an initial Firestore Security Rules file and Emulator Suite tests:

- `firebase/firestore.rules` uses school membership documents to resolve active roles.
- Guardian reads require a verified guardian-link document tied to the signed-in UID and student ID.
- Teacher attendance writes require an active exact class/subject assignment and verify that the student belongs to the submitted class.
- Attendance document IDs must equal the operation ID to provide a first idempotency guard.
- Teacher result writes are create-only drafts; only an administrator can update/publish them.
- Fee payment documents are deliberately read-only from clients. This preserves the current PostgreSQL design's stronger row-lock/trigger overpayment protection rather than pretending Firestore rules can safely reproduce it.
- `firebase/firestore.rules.test.js` contains synthetic emulator tests for unauthenticated access, role escalation, cross-parent access, guardian self-verification, teacher scope, attendance idempotency key, cross-class attendance, suspended membership, and blocked client-side payment posting.
- `.github/workflows/firestore-rules.yml` runs the Firestore emulator tests on relevant pull requests and main-branch changes.

## Prototype limitations and review warnings

This is an initial rules prototype, **not approved for production**. The rules and tests have not yet been executed in GitHub Actions at the time this update was written. The current rules still need a full pass for Firestore query compatibility, class/subject document design, result publication workflow, admin bootstrap, audit-event creation, and the full security matrix.

In particular:
- The first administrator provisioning process is not implemented.
- The class roster helper expects an administrator-maintained `assignedTeacherUids` array on each class document; this must be kept consistent with subject-level assignment documents by trusted admin workflows.
- Firestore rules cannot enforce uniqueness of an arbitrary field across a collection. The attendance document-ID convention is only safe if all clients use the operation ID as the document ID and rules validate it consistently.
- Client-side payment posting remains disabled. A trusted server-side transaction would be required to safely support payment acceptance, concurrent balance checks, reversals, and immutable receipts.
- Firestore offline cache may retain data on a device after remote membership revocation until the device reconnects; rules cannot remotely erase an offline device's cache.
- No Firestore dependency has been added to the production Flutter app, no production database has been created, and no real student information has been entered.

The prototype must pass CI and receive a further rules review before any app integration is considered.


## Security hardening update (3 December 2026)

The prototype was tightened after reviewing the first rules and test pass:

- Membership reads now use explicit parentheses around self-read versus administrator-read authorization.
- An administrator cannot change their own membership role or status through the client rules; another active administrator must make that change.
- Guardian-link creation is limited to pending requests. Only an administrator can change a link, and the student/guardian identities cannot be swapped during an update.
- Teacher result creation now checks required identity fields, restricts the allowed field set, verifies that the student belongs to the submitted class, and permits only draft creation.
- Administrator result updates preserve the student, class, and subject identity and restrict the state to draft or published.
- Added regression tests for pending guardian links, cross-class result attempts, teacher draft-only result entry, administrator self-role changes, and teacher access to fee invoices.
- Added a manual workflow trigger so the rules suite can be run deliberately as well as on pull requests and main-branch changes.

The expanded suite now contains 16 test cases. GitHub Actions run 6 was observed starting for the latest workflow commit; its job was still running when this document was updated. No passing result is claimed yet.

These changes reduce specific risks but do not solve the outstanding admin bootstrap, query-scope, audit, backup/restore, offline-cache, and payment-processing gates. This remains a non-production prototype.


## First emulator CI result (3 December 2026)

GitHub Actions run 6 completed successfully for the initial expanded rules suite:

- Firestore Emulator started successfully.
- Dependency installation completed.
- **16 tests passed; 0 failed.**
- The job and workflow concluded with success.

This confirms the rules syntax and the 16 test scenarios in that run execute successfully in the emulator. It does **not** certify the complete system or production readiness.

After that successful run, three additional test areas were added to the test file:
- isolation between different school namespaces;
- denial of an unfiltered teacher roster query and allowance of an assigned-class query;
- guardian access to published results but denial of draft results.

Those three newer tests have not yet been confirmed by a subsequent CI run. They must not be counted as passing until a new workflow run reports success.


## Additional access tightening (3 December 2026)

A further review found that users whose school membership had been suspended could still read their own guardian-link or teacher-assignment document. These documents did not expose the full student record, but access should still follow current membership status. The rules now require an active guardian membership to read guardian links and an active teacher membership to read teacher assignments.

Two more negative tests were added for suspended guardians and suspended teachers. Together with the three previously added tests for school isolation, scoped roster queries, and published-versus-draft results, the current test file contains 23 scenarios.

A fresh GitHub Actions run subsequently verified all 23 scenarios on commit `1340787f1f1d1b492f2f3897c9a77892f779d1c1`. Workflow run 13 (ID `47075338480`) completed successfully; the Firestore emulator job reported **23 passing (3s), 0 failing**. This run includes the two membership-provisioning tests added in that commit. The later documentation-only bootstrap assessment did not change rules or tests. This is a successful prototype test milestone, not production certification.

## One-time first-administrator bootstrap assessment (3 December 2026)

A possible Spark-only bootstrap is available as a **manual project-owner operation**, not an in-app feature:

1. In Firebase Console, the project owner creates the first administrator's email/password account in Authentication. The app must not expose public sign-up.
2. The owner copies that account's Firebase Authentication UID from the user list.
3. Only after a Firestore database is deliberately created in the correct region, the owner uses the Firebase Console's privileged data editor to create the first school membership document at `schools/{schoolId}/members/{uid}`.
4. The document must contain the exact UID, `role: school_admin`, and `status: active`. The owner must verify the UID character-for-character and keep the project-owner account protected with strong authentication.
5. The first administrator signs in. From then on, membership creation is restricted by rules to an active school administrator, and the rules do not allow an administrator to create another administrator through the client. A second administrator would require a separately controlled owner-side operation.

This approach avoids a public first-admin claim and does not require a paid Cloud Function. It is **not yet an approved operational procedure**: the actual Firebase Console workflow has not been performed or tested, Firestore is not yet created, and there is no tested recovery procedure if the first administrator loses access. The project owner must retain secure control of the Firebase project. Never put a service-account key or Firebase Admin SDK credential in the app, browser, repository, or a phone-shared file.

The email/password provider being enabled does not itself grant school access. Authentication accounts without an active membership document must remain unable to read school data. The mobile app must not offer self-service account creation; accounts should be provisioned by the school owner/admin through a controlled process. This must be verified in the actual app before release.

Two additional emulator scenarios now explicitly check that a school administrator cannot create another administrator through client rules and that a teacher cannot create a membership. The 23-scenario rules suite has now passed in GitHub Actions. The manual Firebase Console bootstrap and account-recovery process remain unperformed and unverified, so this assessment does not close the bootstrap decision gate.



## Further regression tests added (3 December 2026)

Three more negative tests were added after the 23-test successful CI run:
- a guardian cannot read another guardian's link document;
- a teacher cannot read another teacher's assignment document;
- a teacher cannot publish or edit a draft result.

The test source now contains 26 scenarios. No successful workflow result has yet been observed for this latest three-test addition. The verified CI count therefore remains 23 until the next run completes.


## CI trigger repair (3 December 2026)

The workflow file was initially present only on the feature branch. GitHub uses the base branch's workflow definitions for pull-request events, so a workflow newly introduced only in the PR branch may not run for that same PR. A minimal copy of the Firestore rules test workflow has now been added to `main` at `.github/workflows/firestore-rules.yml`, with pull-request path filters and a manual dispatch trigger. The feature branch still carries its matching workflow file. The next PR synchronization should now cause GitHub to evaluate the 26-scenario suite. The three newer scenarios remain unverified until the actual run completes successfully.


## Latest security test verification (3 December 2026)

GitHub Actions workflow run 18 completed successfully for commit `5dc9d40d664409d242c07a6b20f70285b5f79e73` (job `firestore-rules`, run ID `47076238375`). The Firestore emulator output reports **26 passing (5s)** and the script exited with code 0. This includes the three additional regression scenarios for cross-guardian link reads, cross-teacher assignment reads, and teacher attempts to publish/edit a draft result. This verifies the rules against the synthetic emulator test suite only; it does not constitute an independent security audit or production approval.


## Latest security verification — 27 scenarios (3 December 2026)

This section supersedes earlier statements above that the 27-scenario run was still pending. GitHub Actions workflow run 47076671832 completed successfully for commit `a3d29adf052b4b90f8c11754e4d392acf5b6a88d`. The Firestore emulator job completed with **27 passing (5s), 0 failing**, and the test script exited successfully (code 0).

The additional regression scenario verifies that an administrator cannot promote a non-admin member to `school_admin` through client rules. This result confirms the current 27 synthetic emulator scenarios only. It is not an independent security audit, does not prove backup/restore or account recovery, and does not approve production use. No Firestore database has been created and no real school records have been entered.


## Follow-up access review — subject and billing-data scope (3 December 2026)

A further least-privilege review found that the earlier prototype allowed any active teacher to read every subject document in the school. That was broader than the intended role boundary. Teacher subject reads now require the subject document to carry an explicit `assignedTeacherUids` entry for the signed-in teacher; an ordinary teacher role alone no longer grants school-wide subject access. This is an admin-maintained field and must eventually be kept consistent with the assignment records by a trusted workflow.

Four synthetic regression scenarios were added:
- a teacher can read only a subject explicitly assigned to them;
- a teacher cannot read a student in an unassigned class;
- a guardian can read an invoice only for their verified child;
- a suspended administrator cannot continue reading school or student data.

The updated test workflow is running. These four scenarios must not be counted as passing until GitHub Actions completes successfully and reports the full total.

## Remaining blockers — not production-ready

Even if the expanded rules suite passes, the following critical requirements remain unproven and are not solved by emulator tests:

1. **Administrator bootstrap and recovery:** the first admin's account and membership still require a privileged manual Firebase Console operation. The real procedure and recovery if the owner/admin loses access have not been rehearsed.
2. **Audit trail:** the prototype currently denies all client writes to `auditEvents`. This prevents forged edits but also means the app cannot create a complete trusted audit trail. There is no trusted server or tested atomic rules pattern enforcing an audit event for every sensitive mutation.
3. **Backup and restore:** there is no implemented encrypted export, independent storage destination, key-recovery plan, or successful restore drill. Spark's free tier does not provide the managed backup features required by this project.
4. **Offline revocation and shared devices:** remote suspension cannot erase data already cached on a phone that remains offline. A real-device sign-out/account-switch/cache test is still required.
5. **Fees:** payment posting is intentionally blocked. Invoice creation and payment recording are not a complete working fee system in this Firestore-only prototype.
6. **Query and field minimization:** full role-by-role query compatibility and separation of sensitive student fields have not been completed.
7. **Operational capacity:** no quota forecast has been validated against the school's actual population and use. Spark quotas are finite and can interrupt service when exceeded.

Therefore, passing security tests is only one engineering gate. Do not create the production Firestore database, add Firestore to the live Flutter app, publish a release, or load real school records until these blockers are closed. The draft PR remains a feasibility spike, not an app integration.


## Expanded role-scope CI result — 31 scenarios (3 December 2026)

GitHub Actions workflow run 22 (ID `47077464913`) completed successfully for commit `9f212afb05acaf5698a90b20888e28c2580fab89`. The Firestore emulator reported **31 passing (4s), 0 failing**, and the script exited with code 0.

This run verifies the four new scenarios covering explicit teacher subject access, teacher access to students outside assigned classes, guardian invoice access limited to the verified child, and denial of school/student reads after an administrator is suspended. It also exercises the updated subject rule that no longer gives every teacher school-wide subject visibility.

This is still a synthetic emulator suite, not a penetration test or independent security audit. The audit trail, real admin recovery, encrypted backup/restore, offline cache behaviour, complete query/field review, and production data design remain unresolved. The Firestore spike remains non-production and must not be connected to real school records.


## Controlled provisioning and write-boundary CI result — 37 scenarios (3 December 2026)

GitHub Actions workflow run 25 (ID `47077651906`) completed successfully for commit `25d6a6a46d6ff3e9608aabf58e68c910f489a1c3`. The Firestore emulator reported **35 passing (4s), 0 failing**.

Two further synthetic tests were then added:
- an authenticated user without school membership cannot read school data or self-provision a membership;
- an active administrator can provision a non-admin staff membership but cannot create a second administrator through the client.

GitHub Actions workflow run 27 (ID `47077713289`) completed successfully for commit `13ce16ef0cb1f8a306f16e599e985d1611d9619d`. The emulator reported **37 passing (6s), 0 failing**, and the script exited with code 0.

The new `FIRESTORE_ADMIN_BOOTSTRAP_RUNBOOK.md` records the owner-side first-admin and recovery procedure as a preparation document only. It has not been rehearsed against Firebase Console. These tests still do not prove production security, administrator recovery, complete audit logging, encrypted backup/restore, or safe offline shared-device behaviour. The spike remains non-production.


## Staff role and scoped subject query review (3 December 2026)

The prototype intentionally provisions a `staff` role but grants it no school-data permissions yet. The school has not approved a detailed secretary/office-staff permission matrix, so this role remains deny-by-default rather than inheriting administrator access. Before production, define exactly which student, attendance, fee, results and communication actions office staff may perform, then add positive and negative tests for each permission.

A further test now checks that teacher subject list queries must include the explicit `assignedTeacherUids array-contains currentUid` constraint; an unfiltered subject list must be denied. This query test and the default-deny staff test are part of the latest CI run and remain pending until that run completes.


Clarification: active staff members may read the top-level school document, which is intended for basic school metadata. The deny-by-default staff role applies to student, attendance, results, invoice, payment and other operational records until a specific staff permission matrix is approved.


## Latest rules verification — 39 scenarios (3 December 2026)

GitHub Actions pull-request workflow run 47078377235 completed successfully for commit `f55871c0bee3a1c19c51c5903c9550a3f5cf1e26`. The Firestore emulator reported **39 passing (5s), 0 failing**, and the test script exited with code 0.

The final two scenarios verify that teachers must use an assignment-scoped subject query and that the `staff` role has no access to learner or finance records until a separate permission matrix is approved. Active members can read the basic school metadata document. The test also confirms the subject rule can evaluate the scoped list query in the emulator.

This remains a prototype rules test only. It does not certify production security, a full data schema, or an operational school deployment.

## Existing Android offline-cache review (3 December 2026)

A separate read-only review of the current Flutter app found an existing sign-out lifecycle:
- the app checks for pending/failed/conflicted work before sign-out;
- it clears downloaded roster, class, invoice, communications, guardian and result-option snapshots in a database transaction;
- it preserves queued drafts and outbox records so sign-out does not silently destroy unsent work;
- the lifecycle repository has tests for account-owned pending-work counts, cache clearing, draft preservation and rollback if cleanup fails.

However, the current local database is standard SQLite, not an app-level encrypted SQLCipher database. Some student-registration drafts are AES-GCM encrypted with a key in Android secure storage, but other offline caches and queued attendance/fee/result payloads are stored as ordinary SQLite values. Android's app sandbox is useful protection, but it is not a substitute for protecting sensitive school data at rest on shared or lost devices. A reviewed database-encryption/key-recovery design and physical Android shared-device tests remain production blockers. Do not load real school records into this app yet.


## Latest emulator verification — 41 scenarios (3 December 2026)

GitHub Actions workflow run 34 (ID `47081482052`) completed successfully for commit `b03c85e79a9fec3740b5226a0bf9a4caaae0f857`. The `firestore-rules` job completed successfully and the Firestore Emulator test output reported **41 passing (4s), 0 failing**.

The four additional regression scenarios cover:
- rejecting private identity/contact fields in the shared student directory;
- preventing guardians and teachers from reading the restricted private student collection;
- allowing the active administrator to read the private student collection;
- maintaining the restricted student directory field boundary.

This updates the verified synthetic emulator test count from 39 to 41. It does not close the outstanding production blockers: no Firestore database or client integration exists, the first-admin bootstrap/recovery is not rehearsed, trusted audit events are not implemented, payments remain blocked, export/restore is not demonstrated, and offline cached data cannot be remotely erased while a device is disconnected. Keep this branch as a draft feasibility prototype.
