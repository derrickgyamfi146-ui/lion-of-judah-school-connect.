# Lion of Judah School Connect

Offline-first school management and parent communication platform for Lion of Judah International School, Ghana.

**Current status: Milestone 1 starter foundation. Not production-ready.**

## Permanent project rules
- No AI dependency in the first release.
- No mandatory paid subscriptions, expiring trials, paid APIs or automatic billing.
- Core data entry and previously downloaded information must work offline.
- Administrator, teacher, parent/guardian and optional student roles.
- Enforce permissions on the server/database, not only in the interface.
- Parents can access only children verified and linked to their account.
- Every school-owned record is scoped to a school.
- Updates must preserve the existing Android installation and local data.
- Use synthetic student data until the school authorizes real data processing.

## Project documents
- docs/PROJECT_SPEC.md — complete product scope and delivery plan.
- docs/ARCHITECTURE.md — offline-first and synchronization design.
- docs/SECURITY.md — role permissions and security requirements.
- docs/AUTH_AND_ACCESS_CONTROL.md — account, membership, and authorization lifecycle.
- docs/API_CONTRACT.md — provider-neutral API, authorized snapshots, and offline sync contract.
- docs/BACKEND_DATABASE_SECURITY.md — school-scoped database model, RLS blueprint, and security tests.
- mobile/pubspec.yaml and mobile/lib/main.dart — Flutter Android starter shell.

## Important hosting limitation
Open-source software can be used without software licence subscriptions. However, remote multi-device access requires internet and an available server. The school's computer must not be the only live server because electricity is unreliable and internet availability is unknown. The school computer can be assessed later for backup or local office use. Do not enter real student data or deploy a public production database until hosting, access controls, backups and school authorization have been verified.

## Development
The Android app is being developed with Flutter. Open the mobile folder in a Flutter-capable cloud development environment, run flutter pub get, then build and test on Android. The starter screen is a shell only: authentication, database persistence, role enforcement and synchronization still need implementation and testing.
