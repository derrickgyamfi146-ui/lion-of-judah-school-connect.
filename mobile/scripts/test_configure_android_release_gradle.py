import json
import tempfile
import unittest
from pathlib import Path

from configure_android_release_gradle import (
    EXPECTED_APPLICATION_ID,
    RELEASE_SIGNING,
    ReleaseConfigurationError,
    configure_release_signing,
)

VALID_GRADLE = f'''plugins {{
    id("com.android.application")
}}

android {{
    namespace = "{EXPECTED_APPLICATION_ID}"
    defaultConfig {{
        applicationId = "{EXPECTED_APPLICATION_ID}"
    }}
    buildTypes {{
        release {{
            signingConfig = signingConfigs.getByName("debug")
        }}
    }}
}}
'''

VALID_FIREBASE = json.dumps({
    "client": [{
        "client_info": {
            "android_client_info": {
                "package_name": EXPECTED_APPLICATION_ID
            }
        }
    }]
})

TEST_ENV = {
    "ANDROID_KEYSTORE_FILE": "/tmp/test-school-upload-key.jks",
    "ANDROID_STORE_PASSWORD": "not-a-real-production-password",
    "ANDROID_KEY_ALIAS": "ci-test-alias",
    "ANDROID_KEY_PASSWORD": "not-a-real-production-password",
}


class ConfigureAndroidReleaseGradleTests(unittest.TestCase):
    def test_dry_run_checks_identity_and_returns_release_configuration(self):
        configured = configure_release_signing(
            VALID_GRADLE,
            VALID_FIREBASE,
            {},
            apply=False,
        )

        self.assertIn('create("schoolRelease")', configured)
        self.assertIn(RELEASE_SIGNING, configured)
        self.assertIn(EXPECTED_APPLICATION_ID, configured)
        self.assertNotIn("not-a-real-production-password", configured)
        self.assertEqual(VALID_GRADLE.count(RELEASE_SIGNING), 0)

    def test_rejects_changed_android_application_id(self):
        changed = VALID_GRADLE.replace(
            EXPECTED_APPLICATION_ID,
            "gh.example.different_school_app",
        )
        with self.assertRaisesRegex(ReleaseConfigurationError, "namespace/application ID"):
            configure_release_signing(changed, VALID_FIREBASE, {}, apply=False)

    def test_rejects_firebase_package_mismatch(self):
        firebase = json.dumps({
            "client": [{
                "client_info": {
                    "android_client_info": {"package_name": "gh.example.other"}
                }
            }]
        })
        with self.assertRaisesRegex(ReleaseConfigurationError, "Firebase Android package"):
            configure_release_signing(VALID_GRADLE, firebase, {}, apply=False)

    def test_rejects_unknown_gradle_release_signing_structure(self):
        changed = VALID_GRADLE.replace(
            'signingConfig = signingConfigs.getByName("debug")',
            'signingConfig = signingConfigs.getByName("unknown")',
        )
        with self.assertRaisesRegex(ReleaseConfigurationError, "could not be safely changed"):
            configure_release_signing(changed, VALID_FIREBASE, {}, apply=False)

    def test_apply_requires_all_protected_signing_settings(self):
        with self.assertRaisesRegex(ReleaseConfigurationError, "setting is missing"):
            configure_release_signing(
                VALID_GRADLE,
                VALID_FIREBASE,
                {},
                apply=True,
            )

    def test_apply_requires_a_nonempty_temporary_keystore(self):
        with tempfile.TemporaryDirectory() as temporary:
            env = dict(TEST_ENV)
            env["ANDROID_KEYSTORE_FILE"] = str(Path(temporary) / "missing.jks")
            with self.assertRaisesRegex(ReleaseConfigurationError, "keystore is missing"):
                configure_release_signing(
                    VALID_GRADLE,
                    VALID_FIREBASE,
                    env,
                    apply=True,
                )

    def test_apply_is_idempotent_after_release_signing_is_configured(self):
        with tempfile.TemporaryDirectory() as temporary:
            key = Path(temporary) / "upload.jks"
            key.write_bytes(b"synthetic-test-keystore")
            env = dict(TEST_ENV)
            env["ANDROID_KEYSTORE_FILE"] = str(key)

            first = configure_release_signing(
                VALID_GRADLE,
                VALID_FIREBASE,
                env,
                apply=True,
            )
            second = configure_release_signing(
                first,
                VALID_FIREBASE,
                env,
                apply=True,
            )
            self.assertEqual(first, second)
            self.assertEqual(first.count('create("schoolRelease")'), 1)
            self.assertIn(RELEASE_SIGNING, first)


if __name__ == "__main__":
    unittest.main()
