# Android Build and Release Notes

## Continuous integration

The GitHub Actions workflow now includes an Android debug-build job. It:
1. checks out the mobile source;
2. generates a temporary Android platform wrapper with Flutter;
3. sets Android minimum SDK to API 23 for the secure-storage plugin;
4. builds a debug APK;
5. uploads the APK as a seven-day workflow artifact.

The Android wrapper is currently generated during CI and is not yet committed under `mobile/android/`. This verifies that the Dart app and Android plugins can be assembled, but it is not yet the final Play Store release setup.

## Before distributing a test APK

- Commit and review the permanent Android platform project.
- Confirm the final Android application ID with the school before the first public release; changing it later creates a different Android app.
- Configure app name, icon, adaptive icon, splash screen and permissions.
- Keep the release signing key private and backed up securely. Never commit it or its passwords.
- Set a permanent versioning policy; every Play Store release must increment versionCode.
- Test on a real Android phone, including secure storage, app restart, update and logout.
- Do not publish real school or student data in test builds.

The CI debug APK is not signed for production distribution. Do not use a debug APK as a Play Store release.
