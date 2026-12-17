#!/usr/bin/env python3
"""Regression tests for the generated Android release-signing Gradle patch."""
from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).with_name("configure_android_release_signing.py")


class AndroidReleaseSigningTests(unittest.TestCase):
    def run_patch(self, source: str) -> tuple[subprocess.CompletedProcess[str], str]:
        with tempfile.TemporaryDirectory(prefix="rhm-gradle-signing-") as directory:
            gradle_file = Path(directory) / "build.gradle.kts"
            gradle_file.write_text(source, encoding="utf-8")
            result = subprocess.run(
                [sys.executable, str(SCRIPT), str(gradle_file)],
                capture_output=True,
                text=True,
                check=False,
            )
            return result, gradle_file.read_text(encoding="utf-8")

    def test_replaces_debug_signing_for_release_build_type(self) -> None:
        source = """plugins {
    id("com.android.application")
}

android {
    namespace = "com.rhm.rhm_mobile"
    buildTypes {
        getByName("debug") {
            applicationIdSuffix = ".debug"
        }
        getByName("release") {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}
"""
        result, patched = self.run_patch(source)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('create("rhmRelease")', patched)
        self.assertIn('signingConfig = signingConfigs.getByName("rhmRelease")', patched)
        self.assertNotIn('signingConfig = signingConfigs.getByName("debug")', patched)
        self.assertIn('rootProject.file("key.properties")', patched)

    def test_adds_release_build_type_when_flutter_template_omits_it(self) -> None:
        result, patched = self.run_patch(
            'plugins { id("com.android.application") }\nandroid { namespace = "com.rhm.rhm_mobile" }\n'
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('getByName("release")', patched)
        self.assertIn('signingConfig = signingConfigs.getByName("rhmRelease")', patched)

    def test_rejects_unrecognized_gradle_structure(self) -> None:
        result, _ = self.run_patch('plugins { id("com.android.application") }\n')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Could not find the generated android", result.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
