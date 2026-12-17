# RHM Mobile Server — verified repository status

**Status date:** 2026-12-17  
**Current main baseline:** `a106e00214637679513cb92e20108f78d2d82e39`  
**Application version:** `0.1.14+15`  
**Core source pin:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

## Current main implementation

- Flutter is the Android UI; Kotlin hosts CPython using Chaquopy.
- Embedded FastAPI/Uvicorn listens only on `127.0.0.1:8765`.
- SQLite is stored in Android app-private storage. The database uses the pinned RHM Core migrations and the Android-specific migration chain.
- Projects, Tasks (list/create), Memory CRUD/search, Conversations, cursor-paginated history, Core ChatService generation, SSE streaming and built-in provider discovery are implemented in the embedded server.
- Current built-in cloud providers are Gemini, DeepSeek and OpenAI. Custom provider onboarding is still a separate proposal in Draft PR #17.
- Provider credentials are stored through Android secure storage and passed into Python through a private MethodChannel. CI uses mocks, not live credentials.
- The automatic Android release workflow is merged. A release is usable only after a stable tag is published, signing identity is verified, and the signed artifact is available.

## Current follow-up pull requests

| PR | State | Scope | Latest verified CI |
|---|---|---|---|
| [#17](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/17) | Draft / open | Dynamic cloud-provider onboarding | Failed Flutter static analysis; Python tests and Flutter unit/widget tests passed; Kotlin tests and APK build were skipped. |
| [#19](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/19) | Draft / open | App update settings and diagnostics | CI run [50146656434](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50146656434) passed, including Flutter tests/analyze, Kotlin tests and ARM64 debug APK packaging. No production release or device upgrade test is implied. |
| API-parity audit | In progress | Project-context endpoint, task PATCH, backend tests and contract corrections | CI pending until pull request is opened. |

## Verified limitations and remaining acceptance

- The embedded Android backend does not currently port the full-server Agent, Audit, Devices, Notifications, MCP or Python/Next.js server-update modules. The Android navigation availability gate hides these modules in embedded mode.
- The current `main` backend does not yet implement the project detail context route or task PATCH route; the API-parity audit branch adds these with tests. Do not install or expect them until merged and released.
- A green CI run validates host-side Python tests, Flutter analysis/tests, Kotlin unit tests and the CI debug package as applicable. It does not prove a real cloud provider request, Chaquopy startup on a phone, notification delivery, package-installer behavior, signing continuity or data-preserving upgrade.
- Physical-device acceptance is still required for Huawei/Android 10 and any newer supported Android versions: cold start, server startup/shutdown, local auth, database persistence, offline/reconnect behavior, Arabic/English RTL/LTR, voice permissions, updater download/checksum/install, and update-in-place data preservation.
- Production package ID is `com.rhm.rhm_mobile`; debug package ID is `com.rhm.rhm_mobile.debug`. They are separate apps with separate app storage.

## Security and release guardrails

- Never expose the local API to LAN/public interfaces or weaken Bearer authentication.
- Never store API keys in SQLite, ordinary preferences, API responses or logs.
- Do not modify the separate RHM Core repository.
- Do not replace the production signing key or change package identity during an update.
- Do not report a production release as available until the stable GitHub Release and APK/checksum assets are verified.
