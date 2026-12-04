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

## Encrypted PostgreSQL backup and restore tools

The repository includes provider-neutral scripts for encrypted database backups:

- `backend/scripts/backup-postgres.sh` streams a custom-format `pg_dump` directly into `age` encryption. It does not write an intermediate plaintext dump. The resulting `.dump.age` file is created with restrictive permissions and an atomic final rename.
- `backend/scripts/restore-postgres.sh` first checks that the encrypted archive can be decrypted and listed, then restores it in one PostgreSQL transaction. It refuses to restore into a database that already contains user relations; it never runs `--clean` or drops existing objects.

Install `age` and PostgreSQL client tools that match the major version of the server (the CI test server currently uses PostgreSQL 16). The scripts compare client and server major versions and stop before dumping or restoring when they do not match. Generate an age key pair once with `age-keygen`. Keep the private identity in a separate, access-controlled recovery location; give the backup job only the public recipient. Do not store the private identity beside the database, on the same server as the only backup, in this repository, or in GitHub Actions logs. Record who is allowed to recover it and test access before a real incident.

Example backup (the recipient is public encryption information):

```sh
export DATABASE_URL='postgresql://...'
export BACKUP_AGE_RECIPIENT='age1...'
export BACKUP_DIRECTORY='/secure/local-backups'
bash backend/scripts/backup-postgres.sh
```

The command prints the resulting encrypted backup path. Copy it to an independent, school-approved off-site destination and apply a retention schedule. Do not use GitHub Actions artifacts as the production backup destination. The script does not configure a scheduler or cloud storage; the hosting operator must schedule it and monitor failures.

Example restore to a newly created, empty restore-test database:

```sh
export RESTORE_DATABASE_URL='postgresql://.../school_restore_test'
export BACKUP_AGE_IDENTITY='/secure/recovery/age-identity.txt'
export RESTORE_ALLOW_EMPTY_DATABASE='I_HAVE_VERIFIED_TARGET_IS_EMPTY'
bash backend/scripts/restore-postgres.sh /path/to/lion-school-postgres.dump.age
```

The restore script intentionally refuses a non-empty target. Restore rehearsals must use a separate disposable database and must never point at the live school database. After restoration, run the schema/integrity checks and verify important record counts and pending-operation receipts before approving the backup.

This database archive does not include PostgreSQL cluster roles/global settings, Firebase identities, API secrets, uploaded media held outside PostgreSQL, or unsynchronized records on individual phones. Those require separately approved backup and recovery procedures. An encrypted archive is not a tested backup until an authorized operator has successfully restored it using the separately protected age identity.

CI now generates a throwaway synthetic age key, backs up the synthetic PostgreSQL test database, restores it into a new empty database, and checks a known synthetic row. This proves the scripts' encrypted round-trip in CI only. It does not prove that a production host is provisioned, that a scheduled off-site backup exists, or that the school's real recovery key and restore procedure are available. Keep the production backup/restore release gate closed until those steps have been completed by the school operator.
