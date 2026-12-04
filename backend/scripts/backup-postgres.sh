#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

fail() {
  printf 'PostgreSQL backup failed: %s\n' "$*" >&2
  exit 1
}

: "${DATABASE_URL:?Set DATABASE_URL to the PostgreSQL database to back up.}"
: "${BACKUP_AGE_RECIPIENT:?Set BACKUP_AGE_RECIPIENT to the age public recipient.}"

command -v pg_dump >/dev/null 2>&1 || fail "pg_dump is not installed."
command -v psql >/dev/null 2>&1 || fail "psql is not installed."
command -v age >/dev/null 2>&1 || fail "age is not installed."

server_major=$(psql "$DATABASE_URL" --no-psqlrc --set ON_ERROR_STOP=1 \
  --tuples-only --no-align --command="SELECT current_setting('server_version_num')::integer / 10000")
client_version=$(pg_dump --version | awk '{print $NF}')
client_major=${client_version%%.*}
[[ "$server_major" == "$client_major" ]] ||
  fail "PostgreSQL server major version $server_major does not match pg_dump major version $client_major. Install matching PostgreSQL client tools."

if (( $# > 1 )); then
  fail "Usage: bash backup-postgres.sh [output-file]"
fi

if (( $# == 1 )); then
  output_file=$1
  output_directory=$(dirname -- "$output_file")
  mkdir -p -- "$output_directory"
else
  output_directory=${BACKUP_DIRECTORY:-./backups}
  mkdir -p -- "$output_directory"
  chmod 700 -- "$output_directory"
  timestamp=$(date -u +%Y%m%dT%H%M%SZ)
  output_file="$output_directory/lion-school-postgres-$timestamp.dump.age"
fi

[[ ! -e "$output_file" ]] || fail "Refusing to overwrite an existing backup file."
temporary_file=$(mktemp "$(dirname -- "$output_file")/.lion-school-postgres.XXXXXX")
cleanup() {
  rm -f -- "$temporary_file"
}
trap cleanup EXIT

# The plaintext custom-format dump exists only in the pipe, never as a file.
if ! pg_dump --format=custom --no-owner --no-acl "$DATABASE_URL" |
  age --encrypt --recipient "$BACKUP_AGE_RECIPIENT" > "$temporary_file"; then
  fail "pg_dump or age encryption failed; the incomplete output was discarded."
fi

[[ -s "$temporary_file" ]] || fail "The encrypted backup is empty."
header=$(head -n 1 "$temporary_file" || true)
[[ "$header" == "age-encryption.org/v1" ]] ||
  fail "The output does not have the expected age-encrypted file header."

chmod 600 -- "$temporary_file"
mv -- "$temporary_file" "$output_file"
trap - EXIT

printf '%s\n' "$output_file"
