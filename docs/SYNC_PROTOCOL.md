# Offline Sync Protocol

Status: implementation contract for the first shared-data API. The protocol is provider-neutral and is not yet connected to a live server.

## 1. Goals

- Capture approved work while a device has no internet.
- Preserve work across app closure, phone restart, and app upgrades.
- Retry safely when connectivity returns.
- Never let offline mode bypass current server permissions.
- Avoid duplicate records when a request is retried.
- Surface conflicts instead of silently losing important school data.

## 2. Local operation envelope

Each queued operation must contain:

| Field | Purpose |
|---|---|
| operation_id | Client-generated UUID; unique and immutable |
| school_id | Intended school scope; server must verify membership |
| actor_user_id | Signed-in actor reference; server must compare with session identity |
| entity_type | Allow-listed entity name |
| entity_id | Stable entity identifier |
| operation_type | Allow-listed create/update action |
| payload | Validated fields only; never arbitrary SQL or executable content |
| schema_version | Payload format version |
| created_at_device | Device timestamp for diagnostics, not trusted ordering |
| base_version | Server version last observed, when available |
| client_device_id | Revocable device identifier, not an authentication secret |

The local outbox stores the payload until the server returns a definitive result. Do not remove an item merely because a network request was attempted.

## 3. Suggested API shape

Provider-neutral conceptual endpoints:

- `GET /v1/me` — current identity, active memberships and capabilities.
- `GET /v1/schools/{school_id}/bootstrap` — authorized reference data and a server sync cursor.
- `GET /v1/schools/{school_id}/changes?cursor={cursor}` — authorized changes since cursor.
- `POST /v1/schools/{school_id}/sync-operations` — submit a bounded batch of outbox operations.
- `POST /v1/devices/{device_id}/revoke` — authorized device/session revocation workflow.

These are proposed contracts, not existing deployed endpoints. All endpoints require authenticated transport and server-side authorization.

## 4. Batch request and response

A batch contains a bounded number of operations and a client batch ID. Server processing is per operation, so one invalid operation does not silently erase the result of other operations.

Each operation result has:
- operation_id
- status: accepted, duplicate, rejected, or conflict
- server_entity_id, when relevant
- server_version, when relevant
- server_timestamp
- safe error_code and user-readable explanation, when rejected
- current server representation or conflict reference, when permitted

The client marks an operation synced only after receiving accepted/duplicate. Rejected items remain visible in a review state with a clear reason. Conflict items remain available for authorized resolution.

## 5. Idempotency

The server keeps a unique constraint on operation_id within the appropriate school/operation namespace. Replaying the same operation_id returns its original outcome and must not create a second attendance mark, fee entry, message, or other record.

A client must reuse the same operation_id when retrying the same logical action. If the user changes the content after a rejection, create a new operation_id and preserve the prior rejected attempt for diagnostics where appropriate.

## 6. Conflict policy

Never resolve every conflict with last-write-wins.

| Data | Policy |
|---|---|
| Attendance draft not yet submitted | Local edits allowed |
| Attendance already submitted | Compare base version; authorized correction with reason |
| Exam marks | Version check; conflict review; audit all corrections |
| Published report cards | No silent overwrite; controlled correction and re-publication |
| Fee/payment entries | Append-only posting/reversal; never overwrite a posted payment |
| Student identity/admission data | Server-controlled edit with conflict review |
| Guardian links and permissions | Online-only, school-admin verification |
| Timetable/homework draft | Merge only where fields are independent; otherwise show conflict |
| Read-only reference data | Server version wins; refresh cache |

## 7. Ordering and timestamps

Device clocks can be wrong. Device timestamps are diagnostic only. Server timestamps and server versions control shared ordering. For a sequence of dependent operations, the client should preserve dependency order and the server should reject operations whose prerequisite is missing.

## 8. Offline user experience

- Show a clear offline indicator and last successful sync time.
- Distinguish saved locally, waiting to sync, synced, rejected, and needs review.
- Keep pending work visible after app restart.
- Do not show a locally captured fee as a confirmed payment.
- Do not show an unpublished mark as a released result.
- Do not promise that a parent has received a message until server delivery is confirmed.
- Explain when a user's access has expired or been revoked and provide a safe sign-in/recovery path.
- Avoid repeatedly prompting for network access while offline.

## 9. Cache boundaries and device safety

- Cache only records required by the user's current role and assigned scope.
- Store a cache owner identity and school membership context.
- On logout or account switch, clear private cached records and pending operations belonging to the previous identity unless a safe, explicit account-recovery flow is designed.
- Do not let a second user on a shared phone view the previous user's cache.
- Apply server-issued deletion/revocation instructions when connected.
- Do not store passwords, access tokens, or secrets in the sync outbox.
- Consider encrypted local storage for sensitive cached data; assess key management on Android before enabling real student data.

## 10. Schema evolution

- Every operation includes schema_version.
- Server supports the currently released client schema and a documented compatibility window.
- Unknown operation types or unsupported schema versions are rejected safely, not guessed.
- Database migrations are additive where practical and transactional.
- App upgrades must not delete local records or pending operations.
- Test upgrades from each supported prior release using a copy of representative test data.

## 11. Operational limits and reliability

- Use bounded batches, pagination, exponential backoff with jitter, and a maximum retry policy.
- Respect Android background execution limits; also sync when the app opens or returns to foreground.
- Network connectivity does not guarantee that the API is reachable.
- A central server and internet are required for users in different Ghanaian towns to share updates in real time.
- If no reliable always-on host is approved, the app can still capture offline work, but cross-location synchronization cannot be promised.
- Back up the server database and test restoration. A backup that has never been restored is not a proven recovery plan.

## 12. Sync acceptance tests

1. Create attendance offline, close/reopen app, and confirm the draft remains.
2. Reconnect and sync; confirm one server record is created.
3. Replay the same operation_id; confirm no duplicate is created.
4. Lose connectivity during upload; retry and confirm idempotency.
5. Submit an operation with another school's school_id; confirm rejection.
6. Submit after membership revocation; confirm rejection.
7. Submit a mark based on an old version; confirm conflict handling.
8. Submit a fee correction; confirm reversal/correction trail rather than overwrite.
9. Upgrade the app with pending outbox items; confirm they survive migration.
10. Switch accounts on a shared device; confirm one account cannot see another account's cache.
11. Paginate a large change feed without skipping or duplicating changes.
12. Restore a server backup in a test environment and verify key records and audit history.

## 13. Release gate

The sync layer is not complete until these tests pass against an actual backend and at least two Android devices. Until then, label offline records as local drafts and use fictional data only.


## 12. First implemented attendance sync slice

The first end-to-end attendance transport is now represented in the repository:

- The Android app stores each attendance draft and outbox operation together in SQLite.
- `AttendanceSyncCoordinator` reads only pending attendance-create operations for the active school and account.
- It maps local snake_case payloads to the API's camelCase schema and does not send the local actor ID as identity.
- It obtains a bearer token through an injected `AccessTokenProvider`; no identity provider is hard-coded.
- The API derives the actor and role from the verified JWT and database membership.
- Accepted and already-applied operations become locally synced and retain the server record ID. Rejected/conflicted items keep their status and error code. Network or malformed-response failures leave pending items intact.
- Local database migrations are additive; server record IDs are added without deleting drafts or outbox entries.

The coordinator is now wired through the authenticated app to the Firebase ID-token provider and exposed on the selected class screen as **Sync saved attendance**. The upload is deliberately manual: no attendance is sent until a teacher taps the action, helping avoid unexpected mobile-data use.

Each tap submits up to 200 queued attendance operations for the signed-in account and school. If more remain, the teacher can tap again. The UI reports synced, rejected and conflicting counts; it does not silently clear local work. A network, authentication or malformed-response failure leaves the affected pending work on the device.

The Firebase client and coordinator wiring are implemented, but no production API URL or server is deployed. No automatic background or connectivity-triggered upload is enabled. Before real school data is used, test the full flow on Android against the deployed API, including interruption/retry, account switching, revoked assignments and app upgrades.
