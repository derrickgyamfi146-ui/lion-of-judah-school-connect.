# Android Build and Release Notes

## Continuous integration

The GitHub Actions workflow includes an Android debug-build job. It:
1. checks out the mobile source;
2. generates a temporary Android platform wrapper with Flutter;
3. sets Android minimum SDK to API 23 for the secure-storage plugin;
4. builds a debug APK;
5. uploads the APK as a seven-day workflow artifact.

The Android wrapper is currently generated during CI and is not yet committed under `mobile/android/`. This verifies that the Dart app and Android plugins can be assembled, but it is not the final Play Store release setup.

**Important:** the CI debug APK is for build verification, not distribution or updating an installed copy. GitHub-hosted runners do not share a persistent debug keystore, so successive debug artifacts may have different signatures; the pubspec development version code is also not a distribution sequence. Android can reject a later debug APK as an update.

## Installable test and production downloads

Use **Publish Android test download** for installable preview APKs. It uses the permanent Android keystore configured in GitHub Actions secrets, builds an optimized signed APK, and shares a timestamp-based increasing version-code scheme with the production-release workflow. The production workflow uses the same key. See `docs/ANDROID_SIGNING.md` for one-time setup.

A first transition from an APK signed with a temporary debug key to the permanent key may require a one-time uninstall/reinstall. Protect any local drafts first. After the permanent-key version is installed, later signed test and production updates can be installed in place when their version codes increase.

## Before distributing a test APK

- Commit and review the permanent Android platform project.
- Confirm the final Android application ID with the school before the first public release; changing it later creates a different Android app.
- Configure app name, icon, adaptive icon, splash screen and permissions.
- Keep the release signing key private and backed up securely. Never commit it or its passwords.
- Set a permanent versioning policy; every Play Store release must increment versionCode.
- Test on a real Android phone, including secure storage, app restart, update and logout.
- Do not publish real school or student data in test builds.

The CI debug APK is not signed for production distribution. Do not use a debug APK as a Play Store release.
