#!/usr/bin/env python3
import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "create_signed_release_manifest.py"
sys.path.insert(0, str(SCRIPT.parent))
from create_signed_release_manifest import build_manifest, write_canonical_manifest


class SignedReleaseManifestTests(unittest.TestCase):
    def test_manifest_binds_exact_apk_bytes_package_tag_and_version(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = Path(directory) / "app-release.apk"
            apk.write_bytes(b"RHM test APK bytes")
            manifest = build_manifest(apk, "v0.1.15", "0.1.15")
            self.assertEqual(
                manifest,
                {
                    "apk": {
                        "name": "app-release.apk",
                        "sha256": hashlib.sha256(apk.read_bytes()).hexdigest(),
                        "size": apk.stat().st_size,
                    },
                    "package_name": "com.rhm.rhm_mobile",
                    "schema_version": 1,
                    "tag_name": "v0.1.15",
                    "version": "0.1.15",
                },
            )

            output = Path(directory) / "dist" / "app-release.manifest.json"
            write_canonical_manifest(manifest, output)
            raw = output.read_bytes()
            self.assertEqual(json.loads(raw), manifest)
            self.assertEqual(raw, json.dumps(
                manifest, ensure_ascii=False, sort_keys=True, separators=(",", ":")
            ).encode("utf-8"))

    def test_rejects_tag_version_mismatch_and_invalid_tag(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = Path(directory) / "app.apk"
            apk.write_bytes(b"APK")
            with self.assertRaises(ValueError):
                build_manifest(apk, "v0.1.15", "0.1.14")
            with self.assertRaises(ValueError):
                build_manifest(apk, "latest", "latest")

    def test_rejects_missing_and_oversized_apk(self):
        with tempfile.TemporaryDirectory() as directory:
            missing = Path(directory) / "missing.apk"
            with self.assertRaises(ValueError):
                build_manifest(missing, "v0.1.15", "0.1.15")

            large = Path(directory) / "large.apk"
            large.write_bytes(b"x" * (100 * 1024 * 1024 + 1))
            with self.assertRaises(ValueError):
                build_manifest(large, "v0.1.15", "0.1.15")


if __name__ == "__main__":
    unittest.main()
