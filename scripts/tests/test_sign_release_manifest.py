#!/usr/bin/env python3
"""Exercise the production release-manifest Java signer with JKS and PKCS12."""

from __future__ import annotations

import base64
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
SIGNER_SOURCE = REPOSITORY_ROOT / "scripts" / "SignReleaseManifest.java"
ALIAS = "rhm-upload"
STORE_PASSWORD = "rhm-ci-store-password"
JKS_KEY_PASSWORD = "rhm-ci-key-password"

VERIFIER_SOURCE = r"""
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.Signature;
import java.security.cert.Certificate;
import java.security.cert.CertificateFactory;

public final class VerifyManifestSignature {
    private VerifyManifestSignature() {}

    public static void main(String[] args) throws Exception {
        if (args.length != 3) {
            throw new IllegalArgumentException(
                "Usage: VerifyManifestSignature <manifest> <signature> <certificate>"
            );
        }
        Certificate certificate;
        try (var input = Files.newInputStream(Path.of(args[2]))) {
            certificate = CertificateFactory.getInstance("X.509")
                .generateCertificate(input);
        }
        Signature verifier = Signature.getInstance("SHA256withRSA");
        verifier.initVerify(certificate.getPublicKey());
        verifier.update(Files.readAllBytes(Path.of(args[0])));
        if (!verifier.verify(Files.readAllBytes(Path.of(args[1])))) {
            throw new SecurityException("Detached manifest signature is invalid");
        }
    }
}
"""


def run(command: list[str], *, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        command,
        check=True,
        capture_output=True,
        text=True,
        env=env,
    )


class SignedManifestSignerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        for executable in ("java", "javac", "keytool"):
            if shutil.which(executable) is None:
                raise RuntimeError(
                    f"{executable} is required; CI must configure a JDK before this test"
                )
        if not SIGNER_SOURCE.is_file():
            raise FileNotFoundError(SIGNER_SOURCE)

    def test_signer_supports_jks_and_pkcs12_and_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory(prefix="rhm-signing-test-") as temporary:
            root = Path(temporary)
            classes = root / "classes"
            classes.mkdir()
            verifier_source = root / "VerifyManifestSignature.java"
            verifier_source.write_text(VERIFIER_SOURCE, encoding="utf-8")

            run([
                "javac",
                "-d",
                str(classes),
                str(SIGNER_SOURCE),
                str(verifier_source),
            ])

            manifest = root / "app-release.manifest.json"
            manifest_bytes = json.dumps(
                {
                    "apk": {
                        "name": "app-release.apk",
                        "sha256": "a" * 64,
                        "size": 123456,
                    },
                    "package_name": "com.rhm.rhm_mobile",
                    "schema_version": 1,
                    "tag_name": "v0.1.14",
                    "version": "0.1.14",
                },
                sort_keys=True,
                separators=(",", ":"),
            ).encode("utf-8")
            manifest.write_bytes(manifest_bytes)

            for store_type in ("JKS", "PKCS12"):
                with self.subTest(store_type=store_type):
                    keystore = root / f"test-{store_type.lower()}.jks"
                    signature_file = root / f"signature-{store_type.lower()}.sig"
                    signature_bytes = root / f"signature-{store_type.lower()}.bin"
                    certificate_file = root / f"certificate-{store_type.lower()}.der"

                    store_password = STORE_PASSWORD
                    key_password = (
                        JKS_KEY_PASSWORD if store_type == "JKS" else STORE_PASSWORD
                    )

                    run([
                        "keytool",
                        "-genkeypair",
                        "-alias", ALIAS,
                        "-keyalg", "RSA",
                        "-keysize", "2048",
                        "-validity", "3",
                        "-dname",
                        "CN=RHM CI Signing, OU=Tests, O=RHM, L=Khartoum, ST=Khartoum, C=SD",
                        "-keystore", str(keystore),
                        "-storetype", store_type,
                        "-storepass", store_password,
                        "-keypass", key_password,
                        "-noprompt",
                    ])

                    env = os.environ.copy()
                    env.update({
                        "ANDROID_KEYSTORE_PASSWORD": store_password,
                        "ANDROID_KEY_PASSWORD": key_password,
                        "ANDROID_KEY_ALIAS": ALIAS,
                    })
                    run([
                        "java", "-cp", str(classes), "SignReleaseManifest",
                        str(manifest), str(signature_file), str(keystore),
                    ], env=env)

                    encoded_signature = signature_file.read_text(
                        encoding="ascii"
                    ).strip()
                    decoded_signature = base64.b64decode(
                        encoded_signature,
                        validate=True,
                    )
                    self.assertTrue(decoded_signature)
                    signature_bytes.write_bytes(decoded_signature)

                    run([
                        "keytool",
                        "-exportcert",
                        "-alias", ALIAS,
                        "-keystore", str(keystore),
                        "-storetype", store_type,
                        "-storepass", store_password,
                        "-file", str(certificate_file),
                    ])
                    verifier_command = [
                        "java", "-cp", str(classes), "VerifyManifestSignature",
                        str(manifest), str(signature_bytes), str(certificate_file),
                    ]
                    run(verifier_command)

                    tampered_manifest = root / f"tampered-{store_type.lower()}.json"
                    tampered_manifest.write_bytes(manifest_bytes + b"\n")
                    tampered_result = subprocess.run(
                        [
                            "java", "-cp", str(classes), "VerifyManifestSignature",
                            str(tampered_manifest), str(signature_bytes),
                            str(certificate_file),
                        ],
                        capture_output=True,
                        text=True,
                    )
                    self.assertNotEqual(
                        tampered_result.returncode,
                        0,
                        "A signature must not authenticate modified manifest bytes",
                    )

                    signature_file.unlink()
                    wrong_password_env = env.copy()
                    wrong_password_env["ANDROID_KEY_PASSWORD"] = "incorrect-password"
                    wrong_password_result = subprocess.run(
                        [
                            "java", "-cp", str(classes), "SignReleaseManifest",
                            str(manifest), str(signature_file), str(keystore),
                        ],
                        capture_output=True,
                        text=True,
                        env=wrong_password_env,
                    )
                    self.assertNotEqual(
                        wrong_password_result.returncode,
                        0,
                        "The signer must fail closed when the key password is wrong",
                    )
                    self.assertFalse(
                        signature_file.exists(),
                        "No signature file may be emitted after a failed key load",
                    )


if __name__ == "__main__":
    unittest.main(verbosity=2)
