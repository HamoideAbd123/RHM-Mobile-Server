# RHM Mobile Server — verified project status

**Status date:** 2026-12-17  
**Main baseline:** `60220bf99bf23b5b03d888ee6f057dac57c16e84`  
**Expanded Notion implementation branch:** `feature/notion-spec-completion-2026-12-17` (open work; not merged)  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`  
**Application version in the baseline:** `0.1.14+15`

## Merged in main

- PR #16: embedded Android runtime feasibility and Core/SQLite foundation.
- PR #17: dynamic cloud-provider onboarding, secure credential bridge, custom OpenAI-compatible providers and provider lifecycle management.
- PR #18: signed Android production release workflow.
- PR #19: automatic app-update settings, diagnostics and download verification.

The main baseline contains Flutter, Kotlin/Chaquopy, loopback FastAPI/Uvicorn, app-private SQLite, Projects/Tasks list/create, Memory CRUD/search, Conversation CRUD/history, Core ChatService/SSE and built-in/dynamic cloud-provider discovery.

## Work proposed in the Notion-spec branch

- Add project context retrieval through the pinned Core compiler.
- Add project rename/archive/restore and preserve existing conversation project scopes on rename.
- Add task editing, optional description clearing, and confirmed task deletion.
- Record audit events for project/task mutations.
- Add encrypted SQLite backup/restore with size, schema and integrity checks, AES-256-GCM, PBKDF2-HMAC-SHA256, MediaStore export, authenticated restore and a SQLite-consistent rollback copy.
- Add Notion requirement traceability, current API contract, architecture, backup and acceptance documentation.

None of the above branch changes are in main or any published APK. The earlier API-parity PR #20 remains open and contains only the initial route-parity subset; the expanded branch is the review candidate for the broader changes.

## CI evidence and limitations

The current implementation branch has generated multiple GitHub Actions runs while files were being updated. Earlier runs were cancelled by newer commits before all stages completed. A final run must be checked against the exact final branch head; do not treat a skipped/cancelled run as a passing build.

CI must pass all of:
1. Python FastAPI/Core SQLite integration tests (including project/task lifecycle and backup/restore).
2. Flutter unit/widget tests and static analysis.
3. Kotlin runtime/backup crypto unit tests.
4. Android ARM64 debug packaging and package-identity checks.

Even a fully green CI run does not validate a real provider key, Android file-picker/MediaStore behavior, backup/restore under process death, update-in-place data retention or Chaquopy behavior on the target device.

## Known embedded-runtime gaps

- Agent registry, durable runs, approvals, bounded concurrency and crash recovery are not yet integrated into the embedded Android runtime.
- Local Files/artifacts upload, metadata, download and preview are not yet integrated.
- Activity/Audit browsing is not exposed, although supported mutations write selected audit events.
- MCP registry/tools/resources/prompts are not integrated into the embedded Android API.
- Voice uses current speech/TTS and chat-streaming capabilities, but full duplex audio, VAD, server cancellation/reconnect and Arabic/Sudanese quality evaluation remain incomplete.
- Core Task does not currently define due date, dependencies, assignee or recurring schedule fields; do not claim these are implemented.
- No user-facing cross-device sync is included. The December 15 standalone decision defers it.

The navigation availability gate must continue to hide unsupported Agent/Audit/Devices/Notifications/MCP/server-update modules in embedded Android mode.

## Release state

The production release workflow is merged, but the latest-release endpoint returned 404 at the last check and no stable `v0.1.14` tag was found. Therefore no production APK is claimed as published by this work. Android updates require a stable GitHub Release containing the expected APK and checksum assets and user approval in the package installer.

## Device acceptance

Still required on the user's phone:
- Cold start, local server startup/stop and restart after Android kills the app.
- Project context, project rename/archive, task edit/delete, Memory CRUD, conversation history and chat streaming.
- Real Gemini/DeepSeek/OpenAI request, quota and network-failure behavior.
- Backup export, restore, wrong-password rejection, tampered-file rejection and preservation of the prior DB.
- Signed app update over the previous production version with SQLite and secure-stored keys preserved.
- Arabic RTL and English LTR, voice permissions, low-memory and storage-limit behavior.

## Explicit guardrails

- No changes to the separate Core repository.
- No direct unreviewed changes to `main`.
- No stable release or signed APK claim without verifying the GitHub Release assets.
- No API keys, tokens, passphrases, private keys or signing secrets in repository code, test fixtures or logs.
