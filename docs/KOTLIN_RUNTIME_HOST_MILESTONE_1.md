# Kotlin Native Runtime Host — Milestone 1

**Status:** implementation started; CI/device verification pending.  
**Branch:** `feature/kotlin-runtime-host-v1`

## Scope delivered in this milestone

- Establish a versioned Flutter-to-Kotlin MethodChannel contract: `com.rhm.rhm_mobile/native_runtime`.
- Expose a diagnostic `ping` and `getRuntimeInfo` call from the Android host.
- Report Android SDK, ABI, package identity, host version, and explicit integration flags.
- Remove the embedded Python probe from application startup and stop packaging the Chaquopy interpreter in this branch's APK.
- Keep the existing Termux bridge intact as a transitional path. This milestone does not yet replace it.

## Explicitly not implemented

The Kotlin host is currently a native capability/diagnostic boundary, not a complete RHM Core runtime. Core services, local storage, agents, MCP, provider routing, background execution, and updater integration remain false/not integrated. No PostgreSQL schema or existing user data is changed.

The previous branch `feature/standalone-android-runtime-poc` remains the isolated Chaquopy proof-of-concept and is not modified by this branch.

## Next implementation slices

1. Extract platform-neutral Core contracts and define a service registry.
2. Implement one small Kotlin local service with unit and contract tests.
3. Introduce a storage interface and a disposable SQLite prototype; do not migrate production data.
4. Add lifecycle-safe service orchestration after defining foreground/background requirements for Android 10.
5. Implement signed release metadata and APK update handoff only after the native host has stable versioning.

## Acceptance

- [ ] Flutter tests and analysis pass.
- [ ] Android ARM64 debug APK builds without Chaquopy/Python packaging.
- [ ] MethodChannel protocol tests pass.
- [ ] Install and test on Huawei Android 10.
- [ ] Verify app startup and no Termux dependency for the native-host diagnostic path.
- [ ] Measure APK size/startup/RAM before claiming performance improvement.
