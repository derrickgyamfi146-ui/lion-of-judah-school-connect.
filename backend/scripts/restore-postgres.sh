#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

fail() {
  printf 'PostgreSQL restore refused or failed: %s\n' "$*" >&2
  exit 1
}

: "${RESTORE_DATABASE_URL:?Set RESTORE_DATABASE_URL to a separately provisioned restore-test database.}"
: "${BACKUP_AGE_IDENTITY:?Set BACKUP_AGE_IDENTITY to the protected age private identity file.}"
: "${RESTORE_ALLOW_EMPTY_DATABASE:?Set RESTORE_ALLOW_EMPTY_DATABASE to the exact confirmation phrase.}"

[[ "$RESTORE_ALLOW_EMPTY_DATABASE" == "I_HAVE_VERIFIED_TARGET_IS_EMPTY" ]] ||
  fail "Set RESTORE_ALLOW_EMPTY_DATABASE=I_HAVE_VERIFIED_TARGET_IS_EMPTY only after checking the target."
[[ $# == 1 ]] || fail "Usage: bash restore-postgres.sh backup-file.dump.age"
backup_file=$1
[[ -f "$backup_file" && -s "$backup_file" ]] || fail "Backup file is missing or empty."
[[ -f "$BACKUP_AGE_IDENTITY" && -s "$BACKUP_AGE_IDENTITY" ]] ||
  fail "The age private identity file is missing or empty."

if [[ -n "${DATABASE_URL:-}" && "$RESTORE_DATABASE_URL" == "$DATABASE_URL" ]]; then
  fail "The restore target must not be the configured source database."
fi

command -v age >/dev/null 2>&1 || fail "age is not installed."
command -v pg_restore >/dev/null 2>&1 || fail "pg_restore is not installed."
command -v psql >/dev/null 2>&1 || fail "psql is not installed."

server_major=$(psql "$RESTORE_DATABASE_URL" --no-psqlrc --set ON_ERROR_STOP=1 \
  --tuples-only --no-align --command="SELECT current_setting('server_version_num')::integer / 10000")
client_version=$(pg_restore --version | awk '{print $NF}')
client_major=${client_version%%.*}
[[ "$server_major" == "$client_major" ]] ||
  fail "PostgreSQL target major version $server_major does not match pg_restore major version $client_major. Install matching PostgreSQL client tools."

# Never clean or overwrite a database during restore. It must be empty already.
existing_objects=$(psql "$RESTORE_DATABASE_URL" --no-psqlrc --set ON_ERROR_STOP=1 \
  --tuples-only --no-align --command="
    SELECT count(*)
      FROM pg_catalog.pg_class AS c
      JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
     WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
       AND c.relkind IN ('r', 'p', 'v', 'm', 'S', 'f');
  ")
[[ "$existing_objects" == "0" ]] ||
  fail "The target database contains user tables or other relations; no data was changed."

# Validate decryption and archive readability before starting the restore transaction.
age --decrypt --identity "$BACKUP_AGE_IDENTITY" "$backup_file" |
  pg_restore --list >/dev/null

# The transaction prevents a partially restored schema if any command fails.
age --decrypt --identity "$BACKUP_AGE_IDENTITY" "$backup_file" |
  pg_restore --exit-on-error --single-transaction --no-owner --no-acl \
    --dbname="$RESTORE_DATABASE_URL"

printf 'Restore completed into the verified-empty target database.\n'
