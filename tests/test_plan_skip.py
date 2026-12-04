"""The decision of the scheduled skip check (.github/scripts/plan_skip.py)."""

import os
import subprocess
import sys
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / ".github" / "scripts" / "plan_skip.py"
NOW = 1_800_000_000  # a fixed "now"
DIGEST = "sha256:" + "a" * 64


def decide(**overrides) -> str:
    """Run the script with a fresh, unchanged scheduled run on main, then the overrides on top."""
    env = {
        "EVENT": "schedule",
        "REF": "refs/heads/main",
        "BASE_NOW": DIGEST,
        "LATEST_BASE": DIGEST,
        "REVISION": "c0ffee",
        "HEAD_SHA": "c0ffee",
        "LATEST_CREATED": "2027-01-15T07:00:00Z",  # NOW is 2027-01-15T08:00:00Z
        "NOW_EPOCH": str(NOW),
        "MAX_AGE_DAYS": "7",
        "SIGNED": "true",
    }
    env.update(overrides)
    env = {k: v for k, v in env.items() if v is not None}
    out = subprocess.run(
        [sys.executable, "-I", str(SCRIPT)],
        env={"PATH": os.environ.get("PATH", ""), **env},
        capture_output=True,
        text=True,
        check=True,
    )
    return out.stdout.strip()


class PlanSkip(unittest.TestCase):
    def test_nothing_changed_skips(self):
        self.assertTrue(decide().startswith("skipped:"))

    def test_only_a_scheduled_run_skips(self):
        for event in ("push", "workflow_dispatch"):
            self.assertTrue(decide(EVENT=event).startswith("build:"), event)

    def test_only_main_skips(self):
        self.assertTrue(decide(REF="refs/heads/testing").startswith("build:"))

    def test_a_changed_base_builds(self):
        self.assertIn("base image changed", decide(BASE_NOW="sha256:" + "b" * 64))

    def test_an_unknown_base_digest_builds(self):
        self.assertTrue(decide(BASE_NOW="").startswith("build:"))
        self.assertTrue(decide(LATEST_BASE=None).startswith("build:"))

    def test_a_new_commit_builds(self):
        self.assertTrue(decide(HEAD_SHA="beef").startswith("build:"))
        self.assertTrue(decide(REVISION="").startswith("build:"))

    def test_an_old_image_builds(self):
        self.assertIn("8 days old", decide(LATEST_CREATED="2027-01-07T08:00:00Z"))

    def test_the_limit_is_exclusive_of_a_fresh_image(self):
        self.assertTrue(decide(LATEST_CREATED="2027-01-09T08:00:01Z").startswith("skipped:"))

    def test_an_unreadable_or_missing_date_builds(self):
        self.assertTrue(decide(LATEST_CREATED="yesterday").startswith("build:"))
        self.assertTrue(decide(LATEST_CREATED="").startswith("build:"))

    def test_an_unsigned_latest_builds(self):
        self.assertIn("not verified as signed", decide(SIGNED="false"))

    def test_a_bad_age_limit_builds(self):
        self.assertTrue(decide(MAX_AGE_DAYS="soon").startswith("build:"))


if __name__ == "__main__":
    unittest.main()
