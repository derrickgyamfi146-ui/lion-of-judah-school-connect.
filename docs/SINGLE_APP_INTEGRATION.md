# Single-app integration workstream

## Goal
Deliver one Android-first Lion of Judah school application. Keep the existing Flutter Android client as the integration target because it already contains the school-scoped PostgreSQL API contract, offline SQLite repositories, attendance and fee synchronization, Firebase identity adapter, guardian verification and role-specific workspaces. Do not combine Flutter/Dart source files directly with the older Expo/React Native/FastAPI snippets.

## Existing GitHub baseline
The current repository README explicitly identifies the app as a development preview. The Android entry point requires a valid HTTPS `SCHOOL_API_BASE_URL`; otherwise it launches the paper-first office setup screen. Even with that URL, Firebase and the API must be configured and deployed. A debug APK is not a production release.

## Features from the earlier Expo/FastAPI source inventory to port
- Admin-controlled Paystack account connection with encrypted secret storage.
- Paystack/Mobile Money transaction initiation, verification, webhook processing and reconciliation.
- Parent/teacher messaging and announcement delivery, including file attachments.
- Role dashboards and school management screens where the Flutter equivalent is incomplete.
- Password recovery and administrator access workflows, after security review.

## Integration rules
1. Keep one mobile client and one authoritative school API/database. Port feature behaviour and business rules, not incompatible framework source files.
2. Keep the existing Android application ID and signing identity unchanged unless the owner explicitly authorizes a migration plan. Current GitHub CI generates `gh.lionofjudah.lion_of_judah_school_connect`; the earlier Expo package ID was `com.emergent.lojschoolapp.tz1w0n`. These are not update-compatible by default.
3. Do not copy embedded test credentials, gate codes, tokens, or API secrets. Rotate any credentials exposed in pasted tests.
4. Do not enable Paystack live mode until webhook authenticity, idempotency, concurrency, reconciliation, audit and refund behaviour are tested.
5. Do not load real student data until production authorization, access controls, whole-database encryption, backups and restore are verified.
6. Keep all school lists empty until authorized school records are loaded. No fictional pupils, staff, attendance, fees, results or messages.

## Remaining blockers before this can be called one finished production app
- Port and test the Expo-only feature set listed above in Flutter and the TypeScript API.
- Complete and test production Firebase configuration and a continuously available HTTPS API/PostgreSQL service.
- Resolve Android package ID and signing-key continuity before replacing an existing installed app.
- Complete physical-device offline/online, account permissions, security, backup/restore and release-signed APK tests.
- Run CI and verify a release artifact. No deployment or release is implied by this branch.

## Changes in this branch
- Applied the school's burgundy and gold visual identity to the current Flutter startup and office workspace screens.
- This is a foundation change only; it does not claim that the Expo features have already been ported or that the app is production-ready.
