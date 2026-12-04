# Firebase Spark Administrator Bootstrap Runbook

Date: 2026-12-03
Status: preparation only — not executed against the live Firebase project.

## Safety rules

- Keep the Firebase project on the no-cost Spark plan. Do not add a billing account or payment card.
- Do not create production Firestore until the production decision gates are approved.
- Do not enable public self-service registration in the school app.
- Never place Firebase Admin SDK service-account keys, private keys, or privileged credentials in the APK, GitHub repository, browser storage, or a phone-shared file.
- Use synthetic records only while testing.
- This procedure is not proof that the app currently supports Firestore. The production Flutter app does not yet use the Firestore SDK.

## Preconditions

Before any live setup:
1. Confirm the Firebase project ID is `lion-of-judah-school-connect`.
2. Confirm the project remains on Spark and no billing account is linked.
3. Confirm Email/Password Authentication is enabled.
4. Confirm the school has chosen the named account holder(s) who will control the Firebase project and school administrator accounts.
5. Complete the security, audit, backup/restore, offline-device and quota decision gates documented in `FIRESTORE_SPARK_FEASIBILITY.md`.

If any precondition is not met, stop.

## First administrator — owner-side bootstrap

This is a privileged manual operation because there is no trusted server-side function in the Spark-only design.

1. In Firebase Console, open Authentication → Users and create the first administrator's email/password account. Do not enable public registration in the app.
2. Verify the email address through the normal account verification flow, and require a strong unique password.
3. Copy the Firebase Authentication UID exactly. Do not use the email address as the UID.
4. Only after the Firestore database has been deliberately created in the selected region, open Firestore Data and create the school document path:
   `schools/lion-of-judah-international-school/members/{AUTH_UID}`
5. Use these exact fields and types:
   - `uid`: string — the exact Authentication UID
   - `role`: string — `school_admin`
   - `status`: string — `active`
   - `displayName`: string — the administrator's approved display name
   - `createdAt`: timestamp — the creation time
6. Re-check that the document ID and `uid` field are identical to the Authentication UID. A mismatch must be corrected before sign-in.
7. The account can only access school data if this membership document exists and the membership is active.

This bootstrap has not been performed or tested. The mobile app has no Firestore integration yet, so creating this document alone will not make the installed app live.

## Second administrator and recovery

- Do not rely on one person/account as the only way to administer the school system.
- A second administrator account must be created and its membership provisioned by the Firebase project owner through the same privileged owner-side process. The client rules intentionally prevent an administrator from creating or promoting another administrator.
- Client-side membership status changes are limited to suspending or revoking non-admin members. A client administrator cannot suspend/revoke another admin because Firestore rules cannot safely count the remaining active admins. The project owner must handle admin suspension, revocation and recovery through a separate trusted owner-side operation.
- Client rules do not reactivate suspended memberships. Reinstatement requires a separately reviewed owner-side provisioning/recovery operation. Revoked membership is terminal and must not be reactivated; create a new approved identity/membership only after reviewing the account history.
- Keep the project-owner account under the control of the school's designated owner, protected by strong authentication and available account-recovery methods.
- If an administrator loses access, the project owner must recover the Authentication account using Firebase's supported account recovery process, then verify the corresponding membership document. Never ask the administrator to share a password or authentication token.
- If the project owner account itself is lost, use the official Google account recovery process. There is no tested in-app recovery route in this prototype.

## Required rehearsal before production

In a disposable test project with synthetic users:
1. Create the first admin using the exact owner-side procedure.
2. Confirm an unapproved signed-in user cannot read school records or create their own membership.
3. Confirm the first admin can provision teacher, guardian and staff memberships but cannot create a second admin from the client.
4. Provision a second admin through the owner-side process and verify both accounts.
5. Suspend one admin and verify that account loses online access.
6. Rehearse recovery of a suspended/lost admin without exposing privileged credentials.
7. Record who owns the project, who holds recovery access, and how access is handed over if staff change.

## Decision

**Not production-approved.** The owner-side setup, second-admin process and account recovery have not been executed or rehearsed. Do not create the production database or load real school information based only on this written runbook.
