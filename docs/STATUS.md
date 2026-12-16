# RHM Mobile Server — branch status

**Status date:** 2026-12-16  
**Active work branch:** `feature/android-python-dependency-poc-v2`  
**Draft PR:** [#16](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/16) — open, not merged  
**Core source pin:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

## Current implementation

The branch implements the agreed standalone Android direction:

- Flutter remains the only mobile UI.
- Kotlin hosts CPython through Chaquopy.
- FastAPI/Uvicorn listens on `127.0.0.1:8765`.
- SQLite lives in the Android app-private database directory.
- Core source is vendored as a pinned mobile integration slice; the separate Core repository is not modified.
- Projects, Tasks and Memory use pinned Core services.
- Conversations support CRUD, project scoping and cursor-paginated history.
- Chat uses Core ChatService, idempotent request IDs, per-conversation serialization and SSE streaming.
- Cloud provider support is limited to Gemini, DeepSeek and OpenAI.
- Provider keys are entered in Flutter settings, stored with Android secure storage and passed to Python through a private MethodChannel.
- The generated APK no longer packages the legacy Termux controller, boot receiver or foreground monitor.

The Python tests include real FastAPI/SQLite integration with mocked LLM adapters. Flutter tests now cover the SSE client request, delta delivery, persisted completion, safe provider error and truncated stream behavior.

## Latest known validation

- The Python integration step passed in CI on the previous pre-test-change branch head.
- The latest commit includes additional Flutter SSE tests and updated settings tests.
- GitHub Actions is rebuilding the pinned Android ARM64 `pydantic-core` wheel before proceeding to Flutter tests, analysis, Kotlin tests and APK build.
- A successful complete APK build for the exact latest head has not yet been confirmed.
- No physical Android device test has been performed in this work session.
- No live cloud provider key or user account is used by CI.

Check the latest results in [GitHub Actions](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions) before treating the branch as build-verified.

## Explicitly not done

- No merge to `main`.
- No merge of PR #16.
- No changes to `rhm-personal-ai-core`.
- No production database migration, PostgreSQL modification or Termux/PRoot invocation.
- No production-signed APK or stable release.
- No physical-device acceptance for Chaquopy startup, API calls, SQLite persistence, cloud generation or process restart.

## Remaining acceptance gates

1. Complete the latest CI run, including Android ARM64 wheel, Flutter tests/analysis, Kotlin tests and debug APK build.
2. Install the debug APK on a physical Android phone and verify cold start/stop, authenticated loopback API and migration initialization.
3. Verify SQLite persistence across application process restart and an app update.
4. Test a real cloud provider using a user-supplied key and confirm streaming/error handling, without committing or sharing the key.
5. Verify that no service is exposed to Wi-Fi/LAN and that no Termux/PRoot dependency is needed by the installed APK.
6. Restore the protected production signing pipeline separately, verify the original signer, and perform a data-preserving in-place update test before release.

## Release policy

The CI artifact is a debug build with package ID `com.rhm.rhm_mobile.debug`. It must not be distributed as an update to the installed production app. Production release requires the intended application ID `com.rhm.rhm_mobile`, the existing signing identity, and explicit data-preservation acceptance.

