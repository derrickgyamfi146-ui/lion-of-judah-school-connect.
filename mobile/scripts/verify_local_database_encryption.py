#!/usr/bin/env python3
"""Fail closed unless the production local database is wired to SQLCipher."""

from __future__ import annotations

import re
import sys
from pathlib import Path


class DatabaseEncryptionConfigurationError(ValueError):
    """Raised when the production database still uses plaintext SQLite."""


def verify_local_database_encryption(
    database_source: str,
    pubspec_source: str,
) -> None:
    """Check the production DB source, driver dependency and key wiring.

    This is a source-level release backstop, not proof of migration, WAL,
    recovery or runtime cryptographic correctness. Those still require the
    full test and approval gates in the encryption release plan.
    """
    if re.search(
        r"""(?m)^\s*import\s+['"]package:sqflite/sqflite\.dart['"]""",
        database_source,
    ):
        raise DatabaseEncryptionConfigurationError(
            "Production LocalDatabase still imports plaintext sqflite. "
            "Signed release is blocked until the encrypted SQLCipher driver is wired."
        )

    if not re.search(
        r"""(?m)^\s*import\s+['"]package:[^'"]*sqlcipher[^'"]*['"]""",
        database_source,
        re.IGNORECASE,
    ):
        raise DatabaseEncryptionConfigurationError(
            "Production LocalDatabase does not import a SQLCipher driver."
        )

    if not re.search(
        r"(?m)^\s*[A-Za-z0-9_]*sqlcipher[A-Za-z0-9_]*\s*:",
        pubspec_source,
        re.IGNORECASE,
    ):
        raise DatabaseEncryptionConfigurationError(
            "pubspec.yaml does not declare a SQLCipher database dependency."
        )

    if "openDatabase(" not in database_source:
        raise DatabaseEncryptionConfigurationError(
            "Production LocalDatabase has no recognizable database open call."
        )

    if not re.search(r"(?m)^\s*(?:password|key)\s*:", database_source):
        raise DatabaseEncryptionConfigurationError(
            "The production database open call does not pass an encryption key."
        )

    secure_store_present = any(
        marker in database_source
        for marker in (
            "FlutterSecureStorage",
            "SecureKeyValueStorage",
            "SecureDatabaseKeyStore",
        )
    )
    if not secure_store_present or not re.search(r"\.read\s*\(", database_source):
        raise DatabaseEncryptionConfigurationError(
            "The database encryption key is not visibly read from secure storage."
        )


def main() -> int:
    mobile_root = Path(__file__).resolve().parent.parent
    database_path = mobile_root / "lib" / "data" / "local_database.dart"
    pubspec_path = mobile_root / "pubspec.yaml"

    try:
        verify_local_database_encryption(
            database_path.read_text(encoding="utf-8"),
            pubspec_path.read_text(encoding="utf-8"),
        )
    except (OSError, DatabaseEncryptionConfigurationError) as error:
        print(f"Release blocked: {error}", file=sys.stderr)
        return 1

    print(
        "SQLCipher driver and secure-key wiring are present. "
        "Runtime migration, WAL, recovery and physical-device evidence "
        "must still pass their separate release gates."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
