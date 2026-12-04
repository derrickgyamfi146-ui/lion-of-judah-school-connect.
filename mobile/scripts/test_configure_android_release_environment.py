"""Regression tests for protected environments on signed Android workflows."""

from pathlib import Path
import unittest


REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
SIGNED_WORKFLOWS = {
    ".github/workflows/android-release.yml": "signed-release",
    ".github/workflows/publish-android-signed.yml": "signed-release",
    ".github/workflows/publish-android-test.yml": "build-and-publish",
}


def _job_block(source: str, job_name: str) -> str:
    lines = source.splitlines()
    start_marker = f"  {job_name}:"
    try:
        start = lines.index(start_marker)
    except ValueError as error:
        raise AssertionError(f"Missing workflow job: {job_name}") from error

    end = len(lines)
    for index in range(start + 1, len(lines)):
        line = lines[index]
        if line.startswith("  ") and not line.startswith("    "):
            end = index
            break
    return "\n".join(lines[start:end])


class SignedAndroidWorkflowEnvironmentTests(unittest.TestCase):
    def test_every_signed_android_workflow_uses_manual_dispatch(self):
        for relative_path in SIGNED_WORKFLOWS:
            with self.subTest(workflow=relative_path):
                source = (REPOSITORY_ROOT / relative_path).read_text(
                    encoding="utf-8"
                )
                self.assertIn("workflow_dispatch:", source)

    def test_every_signed_android_workflow_uses_the_protected_environment(self):
        for relative_path, job_name in SIGNED_WORKFLOWS.items():
            with self.subTest(workflow=relative_path):
                source = (REPOSITORY_ROOT / relative_path).read_text(
                    encoding="utf-8"
                )
                block = _job_block(source, job_name)
                self.assertRegex(
                    block,
                    r"(?m)^    environment: school-production-release$",
                    msg=f"{relative_path} must require the protected release environment",
                )

    def test_every_signed_android_workflow_runs_the_sqlcipher_source_guard(self):
        for relative_path, job_name in SIGNED_WORKFLOWS.items():
            with self.subTest(workflow=relative_path):
                source = (REPOSITORY_ROOT / relative_path).read_text(
                    encoding="utf-8"
                )
                block = _job_block(source, job_name)
                self.assertIn(
                    "verify_local_database_encryption.py",
                    block,
                    msg=f"{relative_path} must reject the plaintext production database",
                )


if __name__ == "__main__":
    unittest.main()
