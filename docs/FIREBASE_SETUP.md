# Firebase email/password authentication setup

Status: the Firebase Android project configuration is present and the Firebase email/password adapter is wired into `main.dart`. Firebase initializes only when a valid HTTPS `SCHOOL_API_BASE_URL` is supplied at build time. The normal build without that setting intentionally opens the paper-first setup screen. The shared school API is not deployed, and no school staff accounts or production backend secrets have been configured.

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

The adapter is wired into `main.dart`, but it is reached only after a valid HTTPS `SCHOOL_API_BASE_URL` is supplied. Without that setting, the app stays on the clearly labelled office setup screen.

For GitHub Actions Android debug builds, set the repository Actions **variable** `SCHOOL_API_BASE_URL` to the school's approved HTTPS API base URL only after the API is deployed and its `/ready` endpoint is healthy. The Flutter workflow passes this value through `--dart-define` to the APK. If the variable is absent, CI deliberately produces a setup-preview APK; it does not create a fake server address or imply that shared school services are connected. The URL is configuration, not a secret; database credentials and Firebase service-account keys must never be stored in this variable or in the APK.

## Firebase Console steps

1. Open the existing Firebase project `lion-of-judah-school-connect` in the Firebase Console and verify its settings.
2. Keep the project on the Spark no-cost plan. Do not add billing.
3. Verify that the registered Android application ID is `gh.lionofjudah.lion_of_judah_school_connect`.
4. Enable only **Email/Password** under Authentication → Sign-in method.
5. Do not enable Phone, SMS, or public self-service sign-up.
6. Create accounts only for people approved by the school. Record each Firebase UID for secure server-side provisioning.
7. The Android client configuration is already stored at `mobile/firebase/google-services.json`; do not replace it unless the Firebase Android app registration changes. Never include service-account credentials.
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

- Verify the existing Firebase project, Android app registration, and Email/Password sign-in method in the Firebase Console.
- Deploy the API/database and configure a real HTTPS `SCHOOL_API_BASE_URL` plus server-side secrets.
- Deploy the schema and use the one-time trusted operator CLI in `INITIAL_ADMIN_BOOTSTRAP.md` to map the first school-approved Firebase UID to the first `school_admin` membership. This CLI is CI-tested but has not been run on production because no production database exists.
- Complete the separate invitation/provisioning lifecycle for additional teachers, staff and guardians; do not add a public bootstrap or self-sign-up endpoint.
- Verify the Firebase ID token against the Firebase issuer, audience and JWKS in a deployed API, and review the one-hour maximum token age against the school's session-revocation requirements.
- Test expired/disabled accounts, token refresh, network failure, role restrictions, cross-school isolation, logout and device-loss procedures.
- Run CI and a real-device test before merging the provider wiring into the production app.

Until these steps are complete, the installed app remains a preview and no real school account can sign in.
