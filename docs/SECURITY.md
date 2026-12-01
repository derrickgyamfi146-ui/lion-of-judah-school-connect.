# Security and Permissions

## Roles
platform_owner, school_admin, teacher, parent, student (optional).

## Mandatory authorization rules
- Every school-owned record has a non-null school_id.
- Every request checks authenticated identity, school membership, role and record-level permission.
- Parents are restricted to verified guardian-child relationships.
- Teachers are restricted to assigned classes/subjects and approved workflows.
- School administrators are restricted to their own school.
- Platform-owner access to student content is not a default permission.
- Never trust role or school ID supplied by a client without server-side verification.

## Sensitive actions
Audit marks changes, attendance edits, fee entries, parent-child linking, account/role changes, exports and deletion.

## Authentication
Use secure password hashing and session/token handling in the backend. Never store plaintext passwords. Provide recovery, session revocation and administrator-controlled suspension. A shared admin PIN is not an acceptable security boundary.

## Data protection
- Use synthetic test data until school authorizes real processing.
- Encrypt network traffic.
- Protect backups and restrict access.
- Define retention and deletion rules with the school.
- Avoid exposing sensitive student information in lock-screen notifications by default.
- Test authorization before launch.

## Production blocker
Do not deploy a public production database until tenant isolation, row-level authorization, backup restoration and account recovery have been tested.
