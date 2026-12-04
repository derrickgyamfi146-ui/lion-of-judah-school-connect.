#!/usr/bin/env python3
"""Add only the Android permissions and service queries needed for voice UI."""

from __future__ import annotations

import argparse
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ANDROID_NS = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ANDROID_NS)

REQUIRED_PERMISSIONS = (
    "android.permission.INTERNET",
    "android.permission.RECORD_AUDIO",
)
REQUIRED_QUERIES = (
    "android.speech.RecognitionService",
    "android.intent.action.TTS_SERVICE",
)


def _android_attribute(name: str) -> str:
    return f"{{{ANDROID_NS}}}{name}"


def configure_voice_permissions(manifest_source: str) -> str:
    """Return manifest XML with required voice permissions/queries, idempotently."""
    try:
        root = ET.fromstring(manifest_source)
    except ET.ParseError as error:
        raise ValueError("The generated Android manifest is not valid XML.") from error

    if root.tag != "manifest":
        raise ValueError("Expected an Android manifest root element.")

    permission_names = {
        node.get(_android_attribute("name"))
        for node in root.findall("uses-permission")
    }
    for permission in REQUIRED_PERMISSIONS:
        if permission not in permission_names:
            node = ET.Element("uses-permission")
            node.set(_android_attribute("name"), permission)
            root.insert(0, node)

    queries = root.find("queries")
    if queries is None:
        queries = ET.Element("queries")
        application_index = next(
            (index for index, child in enumerate(root) if child.tag == "application"),
            len(root),
        )
        root.insert(application_index, queries)

    existing_actions = {
        action.get(_android_attribute("name"))
        for action in queries.findall("./intent/action")
    }
    for action_name in REQUIRED_QUERIES:
        if action_name in existing_actions:
            continue
        intent = ET.SubElement(queries, "intent")
        action = ET.SubElement(intent, "action")
        action.set(_android_attribute("name"), action_name)

    ET.indent(root, space="    ")
    return ET.tostring(root, encoding="unicode", xml_declaration=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--manifest",
        default="android/app/src/main/AndroidManifest.xml",
        help="path to the generated Android app manifest",
    )
    args = parser.parse_args()

    manifest_path = Path(args.manifest)
    if not manifest_path.is_file():
        print(f"Android manifest not found: {manifest_path}", file=sys.stderr)
        return 1

    try:
        updated = configure_voice_permissions(
            manifest_path.read_text(encoding="utf-8")
        )
        manifest_path.write_text(updated, encoding="utf-8")
    except (OSError, ValueError) as error:
        print(str(error), file=sys.stderr)
        return 1

    print("Android microphone and speech-service permissions are configured.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
