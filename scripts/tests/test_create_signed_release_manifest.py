#!/usr/bin/env python3
import base64
import hashlib
import os
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "create_signed_release_manifest.py"
sys.path.insert(0, str(SCRIPT.parent))
from create_signed_release_manifest import build_manifest, write_canonical_manifest  # noqa: E402


class SignedReleaseManifestTests(unittest.TestCase):
    def test_manifest_binds_exact_apk_bytes_package_tag_and_version(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = Path(directory) / "app-release.apk"
            apk.write_bytes(b"RHM test APK bytes")
            manifest = build_manifest(apk, "v0.1.15", "0.1.15")
            self.assertEqual(
                manifest,
                {
                    "abi": "arm64-v8a",
                    "apk": {
                        "name": "app-release.apk",
                        "sha256": hashlib.sha256(apk.read_bytes()).hexdigest(),
                        "size": apk.stat().st_size,
                    },
                    "channel": "stable",
                    "dependencies": [],
                    "minimum_app_version": "0.1.14",
                    "package_name": "com.rhm.rhm_mobile",
                    "platform": "android",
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

    def test_manifest_can_raise_minimum_supported_app_version(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = Path(directory) / "app-release.apk"
            apk.write_bytes(b"RHM test APK bytes")
            manifest = build_manifest(
                apk,
                "v0.1.15",
                "0.1.15",
                minimum_app_version="0.1.15",
            )
            self.assertEqual(manifest["minimum_app_version"], "0.1.15")
            self.assertEqual(manifest["platform"], "android")
            self.assertEqual(manifest["abi"], "arm64-v8a")
            self.assertEqual(manifest["channel"], "stable")
            self.assertEqual(manifest["dependencies"], [])

            with self.assertRaises(ValueError):
                build_manifest(
                    apk,
                    "v0.1.15",
                    "0.1.15",
                    minimum_app_version="0.1.16",
                )
            with self.assertRaises(ValueError):
                build_manifest(
                    apk,
                    "v0.1.15",
                    "0.1.15",
                    minimum_app_version="01.1.14",
                )

    def test_rejects_missing_and_oversized_apk(self):
        with tempfile.TemporaryDirectory() as directory:
            missing = Path(directory) / "missing.apk"
            with self.assertRaises(ValueError):
                build_manifest(missing, "v0.1.15", "0.1.15")

            large = Path(directory) / "large.apk"
            large.write_bytes(b"x" * (100 * 1024 * 1024 + 1))
            with self.assertRaises(ValueError):
                build_manifest(large, "v0.1.15", "0.1.15")



class ReleaseManifestSignerTests(unittest.TestCase):
    def test_signer_supports_jks_and_pkcs12_without_exporting_private_key(self):
        signer_source = Path(__file__).resolve().parents[1] / "SignReleaseManifest.java"
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            classes = root / "classes"
            classes.mkdir()
            subprocess.run(
                ["javac", "-d", str(classes), str(signer_source)],
                check=True,
                capture_output=True,
                text=True,
            )
            manifest = root / "app-release.manifest.json"
            manifest.write_bytes(
                b'{"apk":{"name":"app-release.apk","sha256":"'
                + b"a" * 64
                + b'","size":123},"package_name":"com.rhm.rhm_mobile",'
                + b'"schema_version":1,"tag_name":"v0.1.15","version":"0.1.15"}'
            )

            for store_type in ("JKS", "PKCS12"):
                with self.subTest(store_type=store_type):
                    keystore = root / f"test-{store_type.lower()}.jks"
                    signature_file = root / f"test-{store_type.lower()}.sig"
                    store_password = "RhmTestStorePass2026!"
                    # PKCS12 keytool providers require the key password to match
                    # the store password. JKS still exercises a separate password.
                    key_password = (
                        store_password
                        if store_type == "PKCS12"
                        else "RhmTestKeyPass2026!"
                    )
                    subprocess.run(
                        [
                            "keytool",
                            "-genkeypair",
                            "-alias",
                            "rhm-test",
                            "-keyalg",
                            "RSA",
                            "-keysize",
                            "2048",
                            "-validity",
                            "2",
                            "-storetype",
                            store_type,
                            "-keystore",
                            str(keystore),
                            "-storepass",
                            store_password,
                            "-keypass",
                            key_password,
                            "-dname",
                            "CN=RHM CI Test, OU=Build Verification, O=RHM, C=SD",
                            "-noprompt",
                        ],
                        check=True,
                        capture_output=True,
                        text=True,
                    )
                    env = os.environ.copy()
                    env.update(
                        {
                            "ANDROID_KEYSTORE_PASSWORD": store_password,
                            "ANDROID_KEY_ALIAS": "rhm-test",
                            "ANDROID_KEY_PASSWORD": key_password,
                        }
                    )
                    subprocess.run(
                        [
                            "java",
                            "-cp",
                            str(classes),
                            "SignReleaseManifest",
                            str(manifest),
                            str(signature_file),
                            str(keystore),
                        ],
                        check=True,
                        capture_output=True,
                        text=True,
                        env=env,
                    )
                    self.assertTrue(signature_file.is_file())
                    signature = base64.b64decode(
                        signature_file.read_text(encoding="ascii"),
                        validate=True,
                    )
                    # RSA-2048 detached signatures are exactly 256 bytes.
                    self.assertEqual(len(signature), 256)

                    # A second, independently generated manifest must not reuse
                    # the previous detached signature.
                    changed_manifest = root / f"changed-{store_type.lower()}.json"
                    changed_manifest.write_bytes(manifest.read_bytes() + b" ")
                    changed_signature_file = root / f"changed-{store_type.lower()}.sig"
                    subprocess.run(
                        [
                            "java",
                            "-cp",
                            str(classes),
                            "SignReleaseManifest",
                            str(changed_manifest),
                            str(changed_signature_file),
                            str(keystore),
                        ],
                        check=True,
                        capture_output=True,
                        text=True,
                        env=env,
                    )
                    self.assertNotEqual(
                        signature_file.read_bytes(),
                        changed_signature_file.read_bytes(),
                    )


if __name__ == "__main__":
    unittest.main()
