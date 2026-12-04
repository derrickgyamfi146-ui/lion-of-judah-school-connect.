import unittest
import xml.etree.ElementTree as ET

from configure_android_voice_permissions import (
    ANDROID_NS,
    REQUIRED_PERMISSIONS,
    REQUIRED_QUERIES,
    configure_voice_permissions,
)

ANDROID_NAME = f"{{{ANDROID_NS}}}name"

BASE_MANIFEST = """<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="gh.lionofjudah.lion_of_judah_school_connect">
    <application android:label="School Connect">
    </application>
</manifest>"""


class ConfigureAndroidVoicePermissionsTests(unittest.TestCase):
    def test_adds_only_required_permissions_and_service_queries(self):
        updated = configure_voice_permissions(BASE_MANIFEST)
        root = ET.fromstring(updated)

        permissions = {
            node.get(ANDROID_NAME)
            for node in root.findall("uses-permission")
        }
        self.assertTrue(set(REQUIRED_PERMISSIONS).issubset(permissions))

        actions = {
            node.get(ANDROID_NAME)
            for node in root.findall("./queries/intent/action")
        }
        self.assertTrue(set(REQUIRED_QUERIES).issubset(actions))
        self.assertIsNotNone(root.find("application"))

    def test_is_idempotent(self):
        first = configure_voice_permissions(BASE_MANIFEST)
        second = configure_voice_permissions(first)
        root = ET.fromstring(second)

        permissions = [
            node.get(ANDROID_NAME) for node in root.findall("uses-permission")
        ]
        actions = [
            node.get(ANDROID_NAME)
            for node in root.findall("./queries/intent/action")
        ]
        for permission in REQUIRED_PERMISSIONS:
            self.assertEqual(permissions.count(permission), 1)
        for action in REQUIRED_QUERIES:
            self.assertEqual(actions.count(action), 1)

    def test_preserves_existing_permissions_and_queries(self):
        existing = BASE_MANIFEST.replace(
            '<application android:label="School Connect">',
            """<uses-permission android:name="android.permission.CAMERA"/>
    <queries>
        <intent>
            <action android:name="com.example.EXISTING_SERVICE"/>
        </intent>
    </queries>
    <application android:label="School Connect">""",
        )
        root = ET.fromstring(configure_voice_permissions(existing))
        permissions = {
            node.get(ANDROID_NAME) for node in root.findall("uses-permission")
        }
        actions = {
            node.get(ANDROID_NAME)
            for node in root.findall("./queries/intent/action")
        }
        self.assertIn("android.permission.CAMERA", permissions)
        self.assertIn("com.example.EXISTING_SERVICE", actions)
        self.assertTrue(set(REQUIRED_PERMISSIONS).issubset(permissions))
        self.assertTrue(set(REQUIRED_QUERIES).issubset(actions))

    def test_rejects_invalid_manifest_xml(self):
        with self.assertRaisesRegex(ValueError, "not valid XML"):
            configure_voice_permissions("<manifest>")


if __name__ == "__main__":
    unittest.main()
