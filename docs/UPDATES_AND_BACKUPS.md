# Updates, Backups and Recovery

## Android update compatibility
- Keep the same Android application ID for every release.
- Protect and securely back up the release signing key.
- Increase versionCode for each release.
- Use database migrations; never wipe the database as an upgrade shortcut.
- Test upgrades from supported prior versions using copied test data.
- Publish through Google Play when the school account and publishing requirements are ready.
- GitHub Releases can be a secondary distribution route; Android still requires compatible signing and user confirmation for APK installation.
- Do not claim silent installation or forced updates; Android controls installation approval and Play Store update timing.

## Data safety
- Local database migrations must be transactional.
- Maintain export formats for school records.
- Keep encrypted backups separate from the primary device/server.
- Test restoration regularly.
- Do not rely on the school computer as the only backup because its power supply is unreliable.
- A backup is not proven until restoration has been tested.

## Release checklist
1. Run automated tests.
2. Test offline data entry and app restart.
3. Test sync retries and duplicate submissions.
4. Test authorization and tenant isolation.
5. Back up test data.
6. Install upgrade over prior version.
7. Verify local records and login remain available.
8. Publish release notes and recovery instructions.
