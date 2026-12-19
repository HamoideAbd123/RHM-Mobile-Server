#!/usr/bin/env python3
"""Static safety checks for the production Android release workflow."""

from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github" / "workflows" / "mobile-release.yml"


class ReleaseWorkflowGuardTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        if not WORKFLOW.is_file():
            raise FileNotFoundError(WORKFLOW)
        cls.workflow = WORKFLOW.read_text(encoding="utf-8")

    def test_release_tag_must_point_to_a_commit_in_main(self) -> None:
        self.assertIn("fetch-depth: 0", self.workflow)
        self.assertIn("git show-ref --verify --quiet refs/remotes/origin/main", self.workflow)
        self.assertIn(
            'git merge-base --is-ancestor "${GITHUB_SHA}" refs/remotes/origin/main',
            self.workflow,
        )

    def test_existing_release_assets_are_never_clobbered(self) -> None:
        self.assertIn("Refuse to overwrite an existing release", self.workflow)
        self.assertGreaterEqual(
            self.workflow.count('gh release view "${TAG}" >/dev/null 2>&1'),
            2,
        )
        self.assertNotIn("--clobber", self.workflow)

    def test_release_stays_draft_until_every_asset_is_uploaded(self) -> None:
        create = self.workflow.index('gh release create "${TAG}"')
        upload = self.workflow.index('gh release upload "${TAG}" "${ASSETS[@]}"')
        publish = self.workflow.index('gh release edit "${TAG}" --draft=false')
        self.assertLess(create, upload)
        self.assertLess(upload, publish)
        draft_section = self.workflow[create:publish]
        self.assertIn("--draft", draft_section)


if __name__ == "__main__":
    unittest.main(verbosity=2)
