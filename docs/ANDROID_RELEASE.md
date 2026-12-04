# Android release and app-update procedure

## Permanent app identity

The generated Android package/application ID is fixed as:

`gh.lionofjudah.lion_of_judah_school_connect`

Do not change the Android organization, Flutter project name, namespace or application ID after the first school release. The Firebase `google-services.json` Android `package_name` must remain identical to this ID. Android treats a different application ID as a different app; it will not install over the existing app and cannot update its stored app data.

The routine CI workflow builds an unsigned/debug APK for testing only. It is not the production release path.

All three manual signed-output workflows are guarded: `android-release.yml` builds signed artifacts,
`publish-android-signed.yml` publishes the production GitHub Release, and
`publish-android-test.yml` publishes a signed prerelease for controlled testing. Each runs the
same SQLCipher source-level guard before signing. Even the test prerelease is held until the
production database encryption wiring exists, because it shares the permanent Android application
ID and signing identity.

All three signed workflows now use the protected `school-production-release` GitHub
environment. The older production and test publishers cannot obtain the permanent signing
secrets or environment approval settings outside that protected environment. Configure its
authorized reviewers and secrets/variables before a real release; do not weaken protection to
make a workflow pass.

## Production database encryption check

Before it checks signing secrets or builds a signed package, the manual release workflow runs
`mobile/scripts/verify_local_database_encryption.py`. This source-level guard rejects the
plain `sqflite` production driver and requires a SQLCipher driver import, a declared SQLCipher
dependency, an encryption key passed into the database-open call, and a visible secure-storage
key read. Routine CI also unit-tests the guard.

**This check is only a backstop against an obvious plaintext-driver release.** It does not prove
migration safety, WAL/SHM handling, crash recovery, key backup, replacement-device restore,
physical-device behavior or real-world data equivalence. Those still require the full test
matrix and school approval in `docs/LOCAL_DATABASE_ENCRYPTION_MIGRATION.md`. The guard
currently blocks because production `LocalDatabase` still imports ordinary `sqflite`.

## Signed release workflow

The manual workflow is `.github/workflows/android-release.yml`. It builds a signed Android App Bundle (AAB) and APK only after all required protected settings are present. The workflow does not generate a new signing key, does not upload a key to the repository, does not publish to the Play Store and does not deploy the backend.

Configure these GitHub repository/environment secrets under the protected `school-production-release` environment:

- `ANDROID_KEYSTORE_BASE64`: base64-encoded permanent Android upload/release keystore.
- `ANDROID_KEY_ALIAS`: alias inside that keystore.
- `ANDROID_KEY_PASSWORD`: password for the private key.
- `ANDROID_STORE_PASSWORD`: keystore password.

Configure these environment variables only after the evidence exists:

- `SCHOOL_API_BASE_URL`: the approved shared API URL, using HTTPS.
- `SCHOOL_LOCAL_DATA_ENCRYPTION_VERIFIED=true`: whole-device local database encryption, migration and key recovery are verified.
- `SCHOOL_BACKUP_RESTORE_VERIFIED=true`: database/device backup and replacement-device restore are rehearsed.
- `SCHOOL_DATA_PROCESSING_APPROVED=true`: school management has approved real learner/staff data processing.
- `SCHOOL_RELEASE_APPROVED=true`: the school has explicitly approved this production release.

The workflow intentionally fails closed when any setting is missing or any gate is not exactly `true`. Do not set a gate just to make the workflow pass. The GitHub environment can additionally require an authorized reviewer before a release job starts.

## Signing-key custody

The permanent keystore is the app's update identity for the selected distribution path. Keep an encrypted offline backup under school-controlled custody, with the recovery password stored separately. Restrict GitHub environment access to authorized release operators. Never commit the keystore, passwords, base64 contents, or `key.properties` to the repository; never print them in build logs.

Do not generate a replacement key as a troubleshooting shortcut. A different signing identity can prevent updates over the installed app. Before the first production release, verify the keystore backup and recovery process with the authorized school operator.

Choose the installation/distribution path before the first production install:

- **Direct APK distribution:** the APKs built by this workflow are signed with the configured keystore. Every future direct APK intended to update those installations must be signed with the same key and use a higher version code.
- **Google Play distribution:** the AAB is signed with the configured upload key. If Google Play App Signing is enabled with a different app-signing key, Google Play will sign delivered APKs with that Play-held key. A direct APK signed with the upload key is not automatically interchangeable with the Play-delivered app. Do not promise switching a phone from direct APK installation to Play installation as an in-place update unless the app-signing key arrangement has been deliberately configured and tested.

The first production-signed installation may also not update over an earlier debug APK installed with the debug certificate. Treat that as a one-time preview-to-production transition; after the first install from the permanent production signing identity, subsequent releases should update in place.

## Build behavior

- The workflow is manual only; it cannot publish a release just because source code was pushed.
- It checks the permanent application ID before signing.
- It uses a monotonically increasing CI build number so subsequent Android releases can be installed as updates.
- It embeds the approved HTTPS API base URL at build time.
- It produces an AAB for a later Play Store upload and an APK for controlled direct installation; their signing behavior must follow the chosen path above.
- It installs the same Android NDK version used by the tested debug-build workflow and caches Gradle dependencies with the open-source basic cache provider.
- Temporary signing material is deleted from the runner after the build, including on failure.

A successful signed build does not prove physical-device installation, Google Play approval, backend availability, or data migration readiness. Test the signed APK as an in-place update on a supported phone before distribution.
