# RHM Mobile Server — verified status

**Status date:** 2026-12-17  
**Current main:** `60220bf99bf23b5b03d888ee6f057dac57c16e84`  
**Application version:** `0.1.14+15`  
**Core source pin:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

## Current main implementation

- Flutter is the Android UI; Kotlin owns Android lifecycle and hosts the embedded Python runtime through Chaquopy.
- FastAPI/Uvicorn listens only on `127.0.0.1:8765`; application routes require the process-local Bearer token.
- SQLite is stored in Android app-private storage and uses the pinned Core migration slice.
- Projects and Tasks support create/list; Memory supports CRUD/search; Conversations support CRUD and paginated history; Chat uses Core ChatService with request idempotency and SSE.
- Cloud providers include Gemini, DeepSeek, OpenAI and the merged dynamic custom OpenAI-compatible provider onboarding.
- Provider credentials use Android secure storage and a private Kotlin MethodChannel. CI uses mocks; it does not verify real provider billing, quota or credentials.
- Android update settings/diagnostics and automatic-check preference are merged. The updater validates release metadata and APK SHA-256 before handing installation to Android.
- The signed production release workflow is merged, but a usable stable release has not yet been published.

## Recent merged pull requests

| PR | Result | Verified detail |
|---|---|---|
| [#16](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/16) | Merged | Embedded FastAPI/SQLite/Core integration baseline. |
| [#18](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/18) | Merged | Signed Android production release workflow. Requires four repository Actions secrets. |
| [#17](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/17) | Merged | Dynamic provider onboarding. Its latest CI run failed at Flutter analysis because of three unguarded BuildContext-after-async findings; the affected provider dialog flows are guarded in PR #21 and must pass its full CI. |
| [#19](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/19) | Merged | App update settings and diagnostics. CI run [50146656434](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50146656434) passed Flutter tests/analyze, Kotlin tests and ARM64 debug packaging. |

## Current follow-up

[PR #21 — API parity and provider lifecycle fixes](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/21) is open against the current main baseline. It:

- Adds authenticated `GET /projects/{name}/context` and the versioned alias, backed by the existing Core context compiler.
- Adds authenticated `PATCH /tasks/{id}` and the versioned alias, validating allowed fields, persisting to SQLite and recording a Core `task.updated` audit event.
- Adds integration tests for context aggregation, authorization, missing resources, valid and invalid task updates, and audit data.
- Fixes the three Flutter `use_build_context_synchronously` findings in provider rename, key-rotation and removal dialogs.
- Does not change migrations, Core source pin, package identity, signing key, listener address or provider credentials.

The earlier API-parity branch was based on an older commit and is not the branch used by PR #21. PR #21 is rebased on current main so merged provider and updater functionality is retained. Do not merge it until its latest CI is green and code review is complete.

## Verified limitations and acceptance gates

1. **Physical-device acceptance:** install on the target Huawei/Android 10 device; verify cold start, runtime start/stop, loopback authentication, project/task/Memory/conversation/chat flows, RTL/LTR, voice permissions and process restart.
2. **SQLite durability:** verify persistence through process death and app update. An uninstall/clear-data removes app-private data; a user-facing encrypted backup/restore flow remains unverified.
3. **Live providers:** test real user-owned keys, model discovery, invalid credentials, quota/rate limits, network loss, cancellation and reconnect. Never place live keys in source control or CI.
4. **Dynamic provider endpoint safety:** URL/DNS checks exist, but resolved IPs are not pinned through the transport; DNS-rebinding time-of-check/time-of-use remains to be closed or formally reviewed.
5. **App releases:** repository release inspection currently shows only a draft prerelease with no assets. Configure the signing Actions secrets, publish a stable matching tag and verify APK/checksum assets before expecting in-app updates.
6. **Signed upgrade:** test package/signature continuity and data preservation with a production-signed APK. The debug package `com.rhm.rhm_mobile.debug` is a different app from `com.rhm.rhm_mobile`.
7. **Excluded server modules:** Agent, Audit browsing, Devices administration, Notifications, MCP server/tool management and Python/Next.js server updates are intentionally unavailable in embedded Android mode. Port them only with their Core services, SQLite-safe schema, authorization, Flutter contracts and acceptance tests.

CI success does not establish physical-device acceptance or real-provider operation. No claim of a production release or phone validation should be made until those checks are observed.
