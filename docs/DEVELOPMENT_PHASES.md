# RHM Mobile Server — Development Phases and Completion Register

**Record date:** 2026-12-23  
**Repository:** [HamoideAbd123/RHM-Mobile-Server](https://github.com/HamoideAbd123/RHM-Mobile-Server)  
**Main baseline at last inspected checkpoint:** `f39dfbf0d92e3fb5701c6214a363c44e212e35d8` (CI run [#51218424467](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/51218424467) was in progress when inspected). Recheck current `main` before using this SHA as a build source.  
**Purpose:** A durable, evidence-based register of Android app delivery, runtime integration, test acceptance and release readiness.

> This file tracks the Android repository only. Core backend implementation and PostgreSQL changes belong in [rhm-personal-ai-core](https://github.com/HamoideAbd123/rhm-personal-ai-core). The Android app has its own SQLite schema and migration history.

## Status legend

- **VERIFIED** — merged and supported by exact-commit automated evidence; device limitations remain explicit.
- **IN PROGRESS** — implementation/review exists, but required gates are incomplete.
- **PLANNED** — documented target; implementation not yet evidenced.
- **BLOCKED** — waiting on a required dependency or acceptance environment.
- **DEFERRED** — intentionally outside the Android MVP.

## Android architecture invariants

1. Flutter owns UI/navigation; Kotlin owns Android lifecycle, secure native bridges and platform integration.
2. Chaquopy hosts CPython in the app process; FastAPI/Uvicorn binds only to `127.0.0.1:8765`.
3. Android data remains in app-private SQLite and local file storage. The app does not require Termux, PRoot, Debian, PostgreSQL, Docker, a LAN listener, Ollama, or a permanent 24/7 daemon.
4. The Core source slice is pinned at `mobile/android/python/RHM_CORE_SOURCE_SHA`. Never sync Core main into the app blindly; review API and migration compatibility first.
5. Android Alembic/SQLite revisions are independent from Core/PostgreSQL migrations. Never copy Core migration identifiers into Android.
6. Provider secrets remain in Android secure storage/controlled process memory; never expose them to Flutter logs, API responses, SQLite, backups, CI artifacts or documentation.
7. A Debug APK is not a production update. Do not publish a stable release until signing identity continuity and on-device update-in-place are proven.
8. Android may terminate the app process. Do not claim background/always-on server behavior.

## Phase register

| Phase | Scope | Current status | Completion evidence / remaining gate |
|---|---|---|---|
| 0 | Repository baseline, architecture and documentation control | **IN PROGRESS** | Main CI and current open PRs must be rechecked by exact SHA. Keep this register, `docs/STATUS.md`, `docs/ROADMAP.md` and Notion synchronized. |
| 1 | Embedded local runtime | **VERIFIED — automated baseline** | Flutter/Kotlin/Chaquopy/FastAPI loopback runtime exists. Verify cold start, app lifecycle, process death and restart on target Android 10 device. |
| 2 | Local data and core app workflows | **VERIFIED — automated baseline** | Projects, Tasks, Memory, Conversations, Chat/SSE, Activity, Files and encrypted backup/restore are implemented. Complete device CRUD, isolation, low-storage, restore-failure and recovery acceptance. |
| 3 | Core API integration and contract parity | **IN PROGRESS** | Pinned Core slice and API client exist. Open PR #71 aligns embedded port 8765 and API contract statuses; do not mark merged until exact-head CI passes and it is merged. |
| 4 | Provider onboarding and secure credentials | **VERIFIED — implementation; device acceptance open** | Gemini/OpenAI/DeepSeek and custom OpenAI-compatible onboarding, secure storage and bounded discovery exist. Test add/verify/rotate/delete, invalid/revoked keys, quota, timeout, network loss and secret non-disclosure on device. Ambiguous keys must require explicit provider choice; never probe multiple vendors. |
| 5 | Chat streaming, cancellation and voice | **VERIFIED — implementation; device acceptance open** | Chat/SSE cancellation and push-to-talk cascade are implemented. PTT is not full-duplex Realtime/VAD/WebRTC. Test cancellation/retry/network interruption and Arabic/Sudanese voice on target phone. Offline recognition remains unproven. |
| 6 | Agent v1 and tool authorization | **VERIFIED — narrow read-only slice** | One freshly confirmed fixed `project.context` action is supported. This is not a general AgentLoop, MCP runtime or arbitrary tool execution. Verify grant revocation, context isolation and interrupted-run recovery on device. |
| 7 | Files, backup and restore | **VERIFIED — implementation; device acceptance open** | Local file blobs and encrypted full-app backup/restore exist. Test Arabic filenames, preview/delete, wrong passphrase, tampering, interrupted restore, blob integrity and data preservation on target phone. |
| 8 | Signed updater and release security | **VERIFIED — updater code; production acceptance open** | Signed manifest, package/platform/ABI/channel/version/hash checks, signer-lineage preflight and redirect-hop validation exist. Verify original signing identity, install/update-in-place and preservation of SQLite/files/credentials/preferences before stable release. |
| 9 | UI design system and reliability remediation | **IN PROGRESS** | RHM design system and provider recovery changes are proposed in PR #70. Exact-head Flutter/Android CI and review are still required. |
| 10 | API contract and loopback port remediation | **IN PROGRESS** | PR #71 sets consistent port 8765 and reconciles API contract status. Exact-head CI/device acceptance required. |
| 11 | Physical-device acceptance and release | **BLOCKED — device/credentials required** | Cold start, process death, resource behavior, provider credentials, Arabic voice, migrations, backup/restore and signed update-in-place need real-device evidence. No stable production release until signing continuity is proven. |

## Recent implementation and evidence

### Embedded runtime and local data
- Flutter UI, Kotlin runtime host, Chaquopy CPython, embedded FastAPI/Uvicorn, loopback-only API and app-private SQLite/file blobs are the accepted architecture.
- App workflows include Projects, Tasks, Memory, Conversations, Chat/SSE, Activity and local Files.
- Android uses cloud provider inference; Ollama/local inference is excluded from the Android MVP.
- Android's migration graph remains independent from Core's PostgreSQL graph.

### Provider, Chat and Agent
- Dynamic provider onboarding supports Gemini, OpenAI, DeepSeek and custom OpenAI-compatible profiles, with secure Android credential handling and validated custom endpoint networking.
- Ambiguous API-key formats require explicit provider selection; do not broadcast a key to multiple providers.
- Chat/SSE cancellation and push-to-talk speech-to-text cascade are implemented; neither proves full-duplex voice or offline recognition.
- Agent v1 is one fixed, freshly confirmed read-only `project.context` action. It is not a general autonomous agent.

### Backup and updater
- Encrypted full-app backup/restore covers Android SQLite and local file blobs; provider keys and bearer tokens are excluded.
- Signed updater validates manifest signature, package identity, version/platform/ABI/channel/hash and signer lineage. SHA-256 alone is integrity, not publisher authenticity.
- Android package installation still requires user approval; silent installation is not promised.

## Current open remediation PRs at the time of this record

These are not merged completion evidence:

- [PR #70 — Apply RHM design system and fix provider recovery](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/70) — Draft/open. Python integration (119 tests), both pinned Ruff checks, Core pin verification, diff check and credential scan were reported passing by the PR description. Flutter/Dart, Android build and device acceptance were not yet established in the inspected PR record.
- [PR #71 — Fix embedded loopback port consistency and API contract status](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/71) — Draft/open. Python integration (119 tests), both pinned Ruff checks, Core pin verification, diff check and credential scan were reported passing by the PR description. Flutter/Dart and target-device checks were still awaiting exact-head CI.

**Merge gate:** merge each PR only after its exact current head passes all required CI jobs and review. After merge, verify post-merge `main` CI and update this file. Do not infer that a PR is merged from its branch existing or its tests passing on an earlier SHA.

## Required acceptance matrix

### Runtime and platform
- [ ] Install/launch on the target Huawei/Android 10 device; cold start and repeated start/stop.
- [ ] Background/foreground, OS process death, force-stop, reboot and recovery behavior.
- [ ] Confirm loopback-only listener and authenticated API boundary.
- [ ] Observe memory, CPU, battery and thermal behavior under sustained chat and file workloads.
- [ ] Verify app permissions, keyboard/insets, RTL Arabic and LTR English.

### SQLite and data
- [ ] Fresh install and upgrade from each supported Android migration head.
- [ ] Preserve populated Memory, Conversations, Messages, Projects and Tasks across upgrade.
- [ ] Verify exactly one supported schema revision and fail-closed behavior for unsupported/multiple revisions.
- [ ] Test transaction interruption, concurrent sends, lease expiry and retry/idempotency.
- [ ] Verify backup/restore, wrong passphrase, tampering, partial restore and file-blob integrity.

### Providers and chat
- [ ] Owner-entered Gemini, OpenAI and DeepSeek credentials; verify provider and model selection.
- [ ] Invalid/revoked key, 401/403, 429/quota, network loss, timeout and long-running response.
- [ ] Chat SSE disconnect, cancellation after partial output, same-request retry and duplicate-mutation prevention.
- [ ] Confirm secrets never appear in logs, SQLite, ordinary preferences, API responses or backup files.
- [ ] Confirm no silent provider/model fallback or unexpected billable service switch.

### Voice and Agent
- [ ] Arabic and Sudanese dialect PTT accuracy on the target phone, with noise and permission denial/revocation.
- [ ] No-network recognition test with Android engine/locale/API level recorded; verify fail-closed behavior if local language pack is absent.
- [ ] Agent fresh confirmation, project isolation, grant revocation, cancellation and process-recovery tests.

### Signed updater and release
- [ ] Verify original production signing certificate and signer lineage.
- [ ] Update an already-installed production package using the same signer.
- [ ] Confirm SQLite, local files, secure provider credentials and preferences survive update-in-place.
- [ ] Test invalid signature/manifest, wrong package/version/ABI, redirect abuse, interrupted download, low storage and installer handoff.
- [ ] Create a stable release only after every mandatory gate above passes.

## Definition of Done for every phase

- [ ] Scope linked to the relevant Core API contract and Notion specification.
- [ ] Code review and regression tests complete.
- [ ] Exact PR-head CI passes: Python integration/static analysis, Flutter tests/analysis, Kotlin tests, ARM64 APK/package/permission checks as applicable.
- [ ] Migration upgrade, data preservation and backup compatibility proven for schema changes.
- [ ] Physical-device acceptance recorded separately from CI.
- [ ] Merge commit and post-merge `main` CI recorded.
- [ ] App version, source SHA, artifact ID/digest and signing channel recorded for any build.
- [ ] `docs/STATUS.md`, `docs/ROADMAP.md`, this register and Notion updated.
- [ ] No Debug APK presented as a production release; no APK supplied from a stale or unverified source SHA.

## Update protocol

1. Update this register only from observable evidence.
2. Append dated results to `docs/STATUS.md` and adjust `docs/ROADMAP.md` when phase state changes.
3. Record exact commit SHA, PR, CI URLs, test counts, artifact IDs and known limitations.
4. Keep Core and Mobile migration histories and source pins separate.
5. Update the Notion plan after repository evidence changes.
6. Do not mark device acceptance complete from CI, emulator assumptions or code inspection alone.

**Last reviewed:** 2026-12-23. This is a progress register and acceptance plan, not a claim that the Android app is production-ready.
