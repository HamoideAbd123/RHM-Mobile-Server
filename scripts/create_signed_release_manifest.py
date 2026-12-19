#!/usr/bin/env python3
"""Create the canonical, signed metadata document for one RHM Android APK."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import tempfile
from pathlib import Path


PACKAGE_NAME = "com.rhm.rhm_mobile"
DEFAULT_MINIMUM_APP_VERSION = "0.1.14"
TAG_PATTERN = re.compile(r"^v(?P<version>0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")
APP_VERSION_PATTERN = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")


def _version_tuple(value: str) -> tuple[int, int, int]:
    if not isinstance(value, str) or not APP_VERSION_PATTERN.fullmatch(value):
        raise ValueError("application version must use canonical MAJOR.MINOR.PATCH")
    return tuple(int(part) for part in value.split("."))


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def build_manifest(
    apk_path: Path,
    tag: str,
    version: str,
    *,
    minimum_app_version: str = DEFAULT_MINIMUM_APP_VERSION,
) -> dict[str, object]:
    if not TAG_PATTERN.fullmatch(tag):
        raise ValueError("tag must use vMAJOR.MINOR.PATCH")
    if tag != f"v{version}":
        raise ValueError("tag and application version do not match")
    if _version_tuple(minimum_app_version) > _version_tuple(version):
        raise ValueError("minimum supported app version cannot exceed the release version")
    if not apk_path.is_file():
        raise ValueError("APK file does not exist")
    size = apk_path.stat().st_size
    if size <= 0 or size > 100 * 1024 * 1024:
        raise ValueError("APK size is outside the supported release limit")
    return {
        "abi": "arm64-v8a",
        "apk": {
            "name": "app-release.apk",
            "sha256": sha256_file(apk_path),
            "size": size,
        },
        "channel": "stable",
        "dependencies": [],
        "minimum_app_version": minimum_app_version,
        "package_name": PACKAGE_NAME,
        "platform": "android",
        "schema_version": 1,
        "tag_name": tag,
        "version": version,
    }


def write_canonical_manifest(manifest: dict[str, object], output: Path) -> None:
    output.parent.mkdir(parents=True, exist_ok=True)
    encoded = json.dumps(
        manifest,
        ensure_ascii=False,
        sort_keys=True,
        separators=(",", ":"),
    ).encode("utf-8")
    fd, temporary_name = tempfile.mkstemp(
        prefix=f".{output.name}.", suffix=".tmp", dir=output.parent
    )
    try:
        with os.fdopen(fd, "wb") as target:
            target.write(encoded)
            target.flush()
            os.fsync(target.fileno())
        os.replace(temporary_name, output)
    except Exception:
        try:
            os.unlink(temporary_name)
        except FileNotFoundError:
            pass
        raise


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apk", required=True, type=Path)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument(
        "--minimum-app-version",
        default=DEFAULT_MINIMUM_APP_VERSION,
    )
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    manifest = build_manifest(
        args.apk,
        args.tag,
        args.version,
        minimum_app_version=args.minimum_app_version,
    )
    write_canonical_manifest(manifest, args.output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
