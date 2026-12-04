import unittest
from pathlib import Path


class SchoolServiceBuildConfigurationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        repository_root = Path(__file__).resolve().parents[2]
        cls.workflow = (
            repository_root / ".github" / "workflows" / "flutter-checks.yml"
        ).read_text(encoding="utf-8")

    def test_debug_build_reads_repository_service_variable(self):
        self.assertIn(
            "SCHOOL_API_BASE_URL: ${{ vars.SCHOOL_API_BASE_URL }}",
            self.workflow,
        )
        self.assertIn(
            '--dart-define="SCHOOL_API_BASE_URL=$SCHOOL_API_BASE_URL"',
            self.workflow,
        )

    def test_configured_url_must_use_https(self):
        self.assertIn('case "$SCHOOL_API_BASE_URL" in', self.workflow)
        self.assertIn("https://*)", self.workflow)
        self.assertIn(
            "SCHOOL_API_BASE_URL must be an approved HTTPS service URL.",
            self.workflow,
        )

    def test_missing_url_is_labelled_as_setup_preview(self):
        self.assertIn("SCHOOL_API_BASE_URL is not configured.", self.workflow)
        self.assertIn(
            "This artifact will open the School Office setup screen",
            self.workflow,
        )
        self.assertIn("not a connected school app", self.workflow)


if __name__ == "__main__":
    unittest.main()
