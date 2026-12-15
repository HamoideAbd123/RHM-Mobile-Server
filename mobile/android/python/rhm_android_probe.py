"""Minimal embedded-Python runtime probe; intentionally imports no RHM Core modules."""

import json
import platform
import sys


def health_json() -> str:
    return json.dumps(
        {
            "status": "ok",
            "runtime": "chaquopy",
            "python": platform.python_version(),
            "implementation": platform.python_implementation(),
            "machine": platform.machine(),
            "executable": sys.executable,
        },
        separators=(",", ":"),
    )
