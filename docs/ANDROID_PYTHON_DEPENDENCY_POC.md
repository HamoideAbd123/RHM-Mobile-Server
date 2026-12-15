# Android Python dependency proof — isolated experiment

**Status:** Experimental branch; not production integration.  
**Branch:** `feature/android-python-dependency-poc-2026-12-16`  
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
