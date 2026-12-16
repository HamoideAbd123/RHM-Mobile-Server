# Android Python dependency proof — isolated experiment

**Status:** Experimental branch; not production integration.  
**Branch:** `feature/android-python-dependency-poc-v2`  
**Purpose:** Determine whether Chaquopy can package the smallest runtime dependency set needed for the proposed local FastAPI + SQLite server.

## Scope

The generated Android APK is configured for ARM64, Python 3.13 and Chaquopy 17.2. The packaging test attempts to include:

- FastAPI 0.162.0
- Uvicorn 0.54.0 (without the `standard` extras)
- SQLAlchemy 2.1.8
- Alembic 1.20.1
- Pydantic 2.14.2 and its pinned dependency chain
- pydantic-settings 2.16.2
- HTTPX 0.28.1
- python-dotenv 1.2.4

It deliberately excludes PostgreSQL/psycopg, cryptography, MCP, CLI packages, and Uvicorn optional native speedups. Those components are outside this dependency-resolution experiment.

## Runtime probe

`RhmEmbeddedPythonRuntime.probe()` starts the embedded interpreter and imports the selected packages. It also creates, writes and reads an in-memory SQLite table. Its JSON result includes safe package/runtime versions only.

This proves package import and SQLite library availability only. It does **not** start FastAPI/Uvicorn, import RHM Core, exercise persistent app storage, or prove device lifecycle behavior.

## Acceptance

- [ ] Chaquopy resolves and packages all dependencies for Android ARM64.
- [ ] Generated Android project compiles and builds an ARM64 debug APK.
- [ ] Probe runs on a physical Android device and returns `status=ok`.
- [ ] Follow-up experiment starts a local FastAPI/Uvicorn listener on loopback.
- [ ] Only after these gates: evaluate RHM Core imports and SQLite schema/migrations.

No production files in the private Core repository or user database are changed by this experiment.


## Build host Python requirement

Chaquopy requires the Python major/minor version on the build machine to match the app's configured version. This experiment configures Python 3.13 in the Android package, so CI now installs Python 3.13 using `actions/setup-python@v7`, verifies both `python` and `python3.13`, and configures Gradle with `buildPython("python3.13")`.

The earlier run failed before pip dependency resolution because the GitHub Actions runner did not have Python 3.13 available on PATH. That result was an environment-preparation failure, not a package compatibility failure.

Reference: [Chaquopy 17.2 buildPython setting](https://chaquo.com/chaquopy/doc/current/android.html#buildpython).

## Native dependency exception: pydantic-core

The initial Android dependency resolution reached the first native extension and failed because PyPI does not publish a CPython 3.13 Android ARM64 wheel for `pydantic-core==2.50.2`. The upstream sdist is pinned by SHA-256 in `scripts/build_android_pydantic_core_wheel.sh`.

For this experiment, CI uses the official Chaquopy-recommended `cibuildwheel` Android target to build a wheel for CPython 3.13, Android API 24, ARM64. The generated wheel is a CI artifact and is copied into the temporary generated Android app so Chaquopy pip can install it through `--find-links`. It is not checked into the repository and is not distributed as a general-purpose wheel.

The wheel-build stage must pass before the Gradle/Chaquopy packaging stage can proceed. A successful cross-compile is not a substitute for the later on-device import test; runtime loading against Chaquopy embedded `libpython` remains a separate acceptance gate.

References:
- [Chaquopy guidance for building and using Android wheels](https://github.com/chaquo/chaquopy/blob/master/server/pypi/README.md)
- [cibuildwheel Android cross-compilation requirements](https://cibuildwheel.pypa.io/en/v4.3.1/platforms/)
- [pydantic-core 2.50.2 source distribution metadata](https://pypi.org/project/pydantic_core/2.50.2/)

## CI correction — cibuildwheel Android architecture selection (2026-12-16)

The first two CI attempts after introducing the native wheel build failed before compiling the source. The cibuildwheel log showed that its automatically detected Android architecture set was `x86_64`, while the build selector requested `cp313-android_arm64_v8a`; consequently, zero build identifiers were selected. This was a target-architecture selection mismatch, not a Rust compiler, source integrity, or package build failure.

The build script now sets `CIBW_ARCHS_ANDROID=arm64_v8a` explicitly alongside `CIBW_BUILD=cp313-android_arm64_v8a`. The next CI run must confirm that one ARM64 target is selected and that the wheel compiles. The wheel, Chaquopy installation, APK build, and physical-device probe remain unverified until their respective stages pass.
