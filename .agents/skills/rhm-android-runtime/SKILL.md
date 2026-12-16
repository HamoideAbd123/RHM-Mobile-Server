---
name: rhm-android-runtime
description: Develop and review the Android-hosted RHM runtime, Kotlin lifecycle, embedded Python hosting, loopback networking, app-private storage, and Flutter integration.
---

# RHM Android Runtime

Use for Android host, Kotlin lifecycle, embedded Python/FastAPI startup, local API client, and Flutter runtime controls.

## Architecture invariants
- Android hosts the server locally while the app/runtime is in use; do not assume a guaranteed 24/7 daemon.
- Kotlin owns Android lifecycle, permissions, foreground-service behavior, startup/shutdown coordination, and secure platform integration.
- Python owns embedded Core/FastAPI service logic.
- Bind only to 127.0.0.1. Never expose the API on 0.0.0.0, Wi-Fi, or public interfaces.
- Use app-private storage for SQLite and runtime files.
- Target architecture does not depend on Termux, PRoot, Debian-in-Termux, or local AI model runtimes.
- Keep cloud model access separate from Android lifecycle code.

## Implementation rules
1. Inspect existing interfaces and tests before editing; extend established abstractions.
2. Keep startup, readiness, failure, cancellation, and shutdown states explicit.
3. Do not block the Android main thread. Bound retries and support cancellation.
4. Treat process death, force-stop, battery restrictions, and permission denial as normal failure modes.
5. Keep loopback authentication enabled. Never log bearer tokens, provider keys, or secrets.
6. Preserve application ID and signing constraints. Never alter signing material.
7. Keep Flutter UI and API contracts synchronized; update tests and docs when contracts change.

## Validation
- Run Kotlin unit tests, Flutter tests, and static analysis.
- Verify ARM64 packaging when native dependencies or Android build configuration change.
- Add tests for lifecycle transitions, startup failure, shutdown, auth, and loopback-only binding.
- Distinguish CI build success from physical-device acceptance.
