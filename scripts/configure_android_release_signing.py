#!/usr/bin/env python3
"""Configure the generated Flutter Android project for signed production releases.

The signing material is created by GitHub Actions from repository secrets and is
never written into tracked source files.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit("usage: configure_android_release_signing.py <app-build.gradle.kts>")

    gradle_path = Path(sys.argv[1])
    if not gradle_path.is_file():
        raise SystemExit(f"Generated Gradle file not found: {gradle_path}")

    text = gradle_path.read_text(encoding="utf-8")
    if "RHM_RELEASE_SIGNING_CONFIGURED" in text:
        raise SystemExit("Release signing has already been configured.")

    android_match = re.search(r"(?m)^android\s*\{", text)
    if android_match is None:
        raise SystemExit("Could not find the generated android { } block.")

    signing_setup = """
// RHM_RELEASE_SIGNING_CONFIGURED
val rhmReleaseKeyProperties = java.util.Properties()
val rhmReleaseKeyPropertiesFile = rootProject.file("key.properties")
check(rhmReleaseKeyPropertiesFile.isFile) {
    "Missing Android release signing properties (key.properties)."
}
rhmReleaseKeyPropertiesFile.inputStream().use {
    rhmReleaseKeyProperties.load(it)
}

"""
    text = text[: android_match.start()] + signing_setup + text[android_match.start() :]

    android_match = re.search(r"(?m)^android\s*\{", text)
    assert android_match is not None
    signing_configs = """
    signingConfigs {
        create("rhmRelease") {
            keyAlias = requireNotNull(rhmReleaseKeyProperties.getProperty("keyAlias"))
            keyPassword = requireNotNull(rhmReleaseKeyProperties.getProperty("keyPassword"))
            storeFile = file(requireNotNull(rhmReleaseKeyProperties.getProperty("storeFile")))
            storePassword = requireNotNull(rhmReleaseKeyProperties.getProperty("storePassword"))
        }
    }

"""
    insert_at = android_match.end()
    text = text[:insert_at] + "\n" + signing_configs + text[insert_at:]

    # Configure the generated release build type regardless of whether the
    # Flutter template spells it as release { } or getByName("release") { }.
    release_match = re.search(
        r'(?:getByName\(["\']release["\']\)|release)\s*\{',
        text,
    )
    if release_match is None:
        # Gradle's Android plugin always provides this build type, so it can be
        # configured through a dedicated block if the Flutter template omits it.
        android_match = re.search(r"(?m)^android\s*\{", text)
        assert android_match is not None
        text = text[:android_match.end()] + """
    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("rhmRelease")
        }
    }
""" + text[android_match.end():]
    else:
        open_brace = text.find("{", release_match.start())
        depth = 0
        close_brace = None
        for index in range(open_brace, len(text)):
            if text[index] == "{":
                depth += 1
            elif text[index] == "}":
                depth -= 1
                if depth == 0:
                    close_brace = index
                    break
        if close_brace is None:
            raise SystemExit("Could not safely parse generated release build type.")
        block = text[open_brace + 1 : close_brace]
        assignment = re.search(r"(?m)^[ \t]*signingConfig[ \t]*=.*$", block)
        if assignment:
            block = (
                block[:assignment.start()]
                + '            signingConfig = signingConfigs.getByName("rhmRelease")'
                + block[assignment.end():]
            )
        else:
            block = (
                '\n            signingConfig = signingConfigs.getByName("rhmRelease")\n'
                + block
            )
        text = text[:open_brace + 1] + block + text[close_brace:]

    if 'signingConfigs.getByName("rhmRelease")' not in text:
        raise SystemExit("Release build type was not assigned the RHM signing identity.")

    gradle_path.write_text(text, encoding="utf-8")
    print("Configured the generated Android release build to use the persistent RHM signing key.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
