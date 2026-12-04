#!/usr/bin/env python3
"""Validate the school Android identity and safely configure release signing."""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path
from typing import Mapping

EXPECTED_APPLICATION_ID = "gh.lionofjudah.lion_of_judah_school_connect"

SIGNING_CONFIG = """    signingConfigs {
        create("schoolRelease") {
            storeFile = file(System.getenv("ANDROID_KEYSTORE_FILE")
                ?: error("ANDROID_KEYSTORE_FILE is required"))
            storePassword = System.getenv("ANDROID_STORE_PASSWORD")
                ?: error("ANDROID_STORE_PASSWORD is required")
            keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                ?: error("ANDROID_KEY_ALIAS is required")
            keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
                ?: error("ANDROID_KEY_PASSWORD is required")
        }
    }
"""

DEBUG_SIGNING_PATTERN = re.compile(
    r'(?m)^(?P<indent>[ \t]*)signingConfig\s*=\s*'
    r'signingConfigs\.getByName\("debug"\)[ \t]*$'
)
RELEASE_SIGNING = 'signingConfig = signingConfigs.getByName("schoolRelease")'


class ReleaseConfigurationError(ValueError):
    """Raised when the generated Android project is not safe to release."""


def _validate_application_identity(
    gradle_source: str,
    firebase_source: str,
) -> None:
    namespace = re.search(r'(?m)^\s*namespace\s*=\s*"([^"]+)"', gradle_source)
    application_id = re.search(
        r'(?m)^\s*applicationId\s*=\s*"([^"]+)"', gradle_source
    )
    if (
        namespace is None
        or application_id is None
        or namespace.group(1) != EXPECTED_APPLICATION_ID
        or application_id.group(1) != EXPECTED_APPLICATION_ID
    ):
        raise ReleaseConfigurationError(
            "The Android namespace/application ID differs from the permanent school app ID."
        )

    try:
        firebase = json.loads(firebase_source)
    except json.JSONDecodeError as error:
        raise ReleaseConfigurationError(
            "The Firebase Android configuration is not valid JSON."
        ) from error

    clients = firebase.get("client") if isinstance(firebase, dict) else None
    if not isinstance(clients, list):
        raise ReleaseConfigurationError(
            "The Firebase Android configuration has no client list."
        )

    packages = set()
    for client in clients:
        if not isinstance(client, dict):
            continue
        client_info = client.get("client_info")
        if not isinstance(client_info, dict):
            continue
        android_info = client_info.get("android_client_info")
        if isinstance(android_info, dict):
            package_name = android_info.get("package_name")
            if isinstance(package_name, str):
                packages.add(package_name)

    if EXPECTED_APPLICATION_ID not in packages:
        raise ReleaseConfigurationError(
            "The Firebase Android package name does not match the permanent school app ID."
        )


def configure_release_signing(
    gradle_source: str,
    firebase_source: str,
    environment: Mapping[str, str],
    *,
    apply: bool,
) -> str:
    """Return the Gradle source with protected signing wired, without writing secrets."""
    _validate_application_identity(gradle_source, firebase_source)

    if "android {" not in gradle_source:
        raise ReleaseConfigurationError("The generated Android Gradle block was not found.")

    configured = gradle_source
    if 'create("schoolRelease")' not in configured:
        configured = configured.replace(
            "android {",
            "android {\n" + SIGNING_CONFIG,
            1,
        )

    if RELEASE_SIGNING not in configured:
        configured, count = DEBUG_SIGNING_PATTERN.subn(
            lambda match: match.group("indent") + RELEASE_SIGNING,
            configured,
            count=1,
        )
        if count != 1:
            raise ReleaseConfigurationError(
                "The generated release build type could not be safely changed from debug signing."
            )

    if apply:
        for name in (
            "ANDROID_KEYSTORE_FILE",
            "ANDROID_STORE_PASSWORD",
            "ANDROID_KEY_ALIAS",
            "ANDROID_KEY_PASSWORD",
        ):
            if not environment.get(name, "").strip():
                raise ReleaseConfigurationError(
                    "A required protected Android signing setting is missing."
                )
        key_file = Path(environment["ANDROID_KEYSTORE_FILE"])
        if not key_file.is_file() or key_file.stat().st_size == 0:
            raise ReleaseConfigurationError(
                "The temporary Android signing keystore is missing or empty."
            )

    return configured


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--apply",
        action="store_true",
        help="write the protected signing configuration into the generated Gradle file",
    )
    args = parser.parse_args()

    gradle_path = Path("android/app/build.gradle.kts")
    firebase_path = Path("firebase/google-services.json")
    if not gradle_path.is_file() or not firebase_path.is_file():
        print("Generated Android Gradle or Firebase configuration is missing.", file=sys.stderr)
        return 1

    try:
        configured = configure_release_signing(
            gradle_path.read_text(encoding="utf-8"),
            firebase_path.read_text(encoding="utf-8"),
            os.environ,
            apply=args.apply,
        )
        if args.apply:
            gradle_path.write_text(configured, encoding="utf-8")
            print("Protected Android release signing configuration applied.")
        else:
            print("Android application identity and release signing template verified.")
    except (OSError, ReleaseConfigurationError) as error:
        print(str(error), file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
