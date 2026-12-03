# Firebase email/password authentication setup

Status: a Firebase Flutter adapter has been added behind the existing provider-neutral authentication boundary. It is not active in the app yet. No Firebase project, Android app registration, school API endpoint, account, or production secret is configured in this repository.

## Selected authentication method

Use Firebase Authentication email/password on the no-cost Spark plan only.

- Do not enable phone/SMS authentication; SMS verification can incur charges.
- Do not add a payment card or upgrade to a paid plan for this project.
- Do not enable public account creation in the app.
- School-approved administrators provision accounts and assign school membership separately.
- A successful Firebase login does not by itself create a school account or grant a role.
- Do not add Firebase service-account JSON, private keys, database credentials, or other server secrets to GitHub or the APK.

Firebase's no-cost plan and quotas can change. Check the current Firebase pricing and usage limits before deployment. Free service is not a promise of zero outages, zero limits, or permanent free availability.

## Mobile adapter

`mobile/lib/auth/firebase_identity_provider.dart` implements the existing `IdentityProviderSessionClient` contract using the official Firebase Auth Flutter SDK.

- Email/password sign-in only.
- The Firebase SDK maintains its native refresh session.
- The app stores the current ID token in Android secure storage.
- The school API helper uses Firebase's cached ID token and lets the Firebase SDK refresh it as needed. This avoids a forced authentication network request for every API call, which is important on limited mobile data.
- Sign-out clears the Firebase session; the existing secure repository clears the app's stored token.
- Firebase identity is not a school role. The server resolves the verified Firebase `sub` to an existing `user_accounts.identity_subject` and checks active membership and row-level permissions.

The adapter is deliberately not wired into `main.dart` until a real Firebase project and approved HTTPS school API endpoint exist.

## Firebase Console steps

1. Open the Firebase Console and create a project for Lion of Judah School Connect.
2. Keep the project on the Spark no-cost plan. Do not add billing.
3. Register the Android application using the exact Android application ID from the Flutter Android project.
4. Enable only **Email/Password** under Authentication → Sign-in method.
5. Do not enable Phone, SMS, or public self-service sign-up.
6. Create accounts only for people approved by the school. Record each Firebase UID for secure server-side provisioning.
7. Use FlutterFire's documented Android configuration process to generate the app configuration. Keep project configuration public client identifiers out of private server-secret stores only where the official Firebase guidance classifies them as client config; never include service-account credentials.
8. Do not activate real school data until the API host, account mapping, backups, and authorization tests are approved.

The Android Firebase client configuration is stored at `mobile/firebase/google-services.json`. The CI Android build copies it to the generated `mobile/android/app/google-services.json` location and applies the Google Services Gradle plugin. The configured package name must remain exactly `gh.lionofjudah.lion_of_judah_school_connect`; do not change it without registering a matching Android app in Firebase.

## Backend JWT configuration

The existing backend uses a configurable JWKS verifier. For Firebase ID tokens, the deployment operator must set:

- `AUTH_JWKS_URL=https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com`
- `AUTH_ISSUER=https://securetoken.google.com/<FIREBASE_PROJECT_ID>`
- `AUTH_AUDIENCE=<FIREBASE_PROJECT_ID>`

Replace the placeholder with the exact Firebase project ID. Store these as deployment configuration, not in the APK. Keep the existing RS256 signature, issuer, audience, expiry and subject checks. The backend accepts a maximum token age of one hour, matching Firebase ID tokens' normal one-hour lifetime; expiry is still checked on every request. Firebase refreshes tokens as needed through its SDK.

The backend must provision the verified Firebase UID as `user_accounts.identity_subject` only after the school has approved the account. Never accept a role, school ID, guardian link, or teacher assignment from Firebase profile fields or the mobile client.

## Remaining work before real sign-in

- Confirm the Android application ID and create the Firebase Android app.
- Add generated Firebase client configuration and initialize Firebase before constructing the adapter.
- Configure a real HTTPS API base URL and deploy the API/database with server-side secrets.
- Add an approved administrator-only account invitation/provisioning workflow.
- Verify the Firebase ID token against the Firebase issuer, audience and JWKS in a deployed API, and review the one-hour maximum token age against the school's session-revocation requirements.
- Test expired/disabled accounts, token refresh, network failure, role restrictions, cross-school isolation, logout and device-loss procedures.
- Run CI and a real-device test before merging the provider wiring into the production app.

Until these steps are complete, the installed app remains a preview and no real school account can sign in.
