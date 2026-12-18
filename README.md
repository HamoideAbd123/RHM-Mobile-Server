# RHM Mobile Server

RHM is an Android application with an embedded local runtime: Flutter UI, Kotlin lifecycle/secure bridges, Chaquopy-hosted CPython, loopback FastAPI, app-private SQLite and local file blobs, with cloud AI providers.

## Accepted Android architecture

```text
Flutter UI
   │ authenticated HTTP + SSE
   ▼
Kotlin Runtime Host
   │ Chaquopy / CPython in the app process
   ▼
FastAPI + Uvicorn (127.0.0.1:8765)
   ├── pinned RHM Core service slice
   ├── app-private SQLite
   ├── app-private local file blobs
   └── cloud Provider Gateway
        ├── Gemini
        ├── OpenAI
        ├── DeepSeek
        └── custom OpenAI-compatible endpoints
```

The Android MVP does not require Termux, PRoot, Debian userland, PostgreSQL, a laptop, LAN exposure, local Ollama inference, a boot receiver, or an always-on/24×7 server. Android may stop the app process; the runtime is managed within the app lifecycle.

The pinned Core source is recorded in `mobile/android/python/RHM_CORE_SOURCE_SHA`. This integration does not modify the separate Core repository or an existing PostgreSQL installation.

## Verified main-branch implementation

Main currently points to `5133a06ae4967de435cd563ad5e3624d824f7f44` and declares app version `0.1.14+15`.

Merged implementation includes:

- Embedded Kotlin/Chaquopy runtime, authenticated loopback FastAPI and app-private SQLite (PR #16).
- Dynamic cloud-provider onboarding, secure credential bridge and custom OpenAI-compatible provider support (PR #17).
- Production Android release workflow and signing checks (PR #18).
- In-app update discovery, diagnostics, download verification and Android installer handoff (PR #19).
- Project context and audited Task PATCH/API parity (PR #21).
- Project rename/archive/restore, confirmed task deletion, Activity feed, private Files, encrypted app backup/restore and Agent control-plane records (PR #22).
- Documentation/architecture synchronization (PR #23).
- Conservative provider/model capability registry, provider-declared model metadata, explicit fallback opt-in and timeout/error contract (PR #24).
- Narrow Android read-only Agent execution: fixed `project.context` tool, fresh confirmation, one-use action authorization, project-grant revalidation, SQLite writer-lock serialization, bounded provider summary and interrupted-run recovery (PR #26).

The merged app contains Conversations/Chat/SSE, Memory, Projects/Tasks, Activity, local Files, encrypted Backup/Restore, provider management and the first restricted Agent execution slice. The Android Chat Completions adapter exposes text chat and SSE only; model metadata is informational and does not authorize adapter capabilities.

## Active implementation candidates

These are open review branches, **not merged features**:

- [PR #29 — signed updater manifest and installed signer preflight](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/29). Adds canonical release metadata signed with the production APK key, candidate APK certificate verification and installed-package signer continuity. Exact-head CI #1042 is running; the previous #1036 failed Flutter analysis due to a duplicate `dart:typed_data` import, now removed.
- [PR #32 — cancellable Chat/SSE generation rebased onto Agent v1](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/32). Adds a Stop action, closes the HTTP response subscription, propagates cancellation through FastAPI/Core/provider adapters, stops TTS and prevents partial-turn persistence. Exact-head CI #1034 passed all stages on head `77058ed` (Python/FastAPI/SQLite, ARM64 wheel, Flutter tests/analyze, Kotlin, Debug APK identity and artifact upload); physical-device latency/acceptance and code review remain open.
- [PR #34 — push-to-talk dictation on cancellable Chat](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/34). Adds bounded speech-to-text dictation, transcript draft handling and voice diagnostics. It depends on PR #32. Exact-head CI #1039 has passed Python, ARM64 wheel, Flutter tests and analysis; Kotlin tests are in progress, APK/package identity still pending.

The earlier PR #28 and PR #30 branches are based on an older chat-cancellation history and are superseded by the rebased PR #32 and dependent PR #34. Do not merge those older branches directly.

## Scope and security boundaries

- FastAPI binds to loopback only and application routes require a process-local bearer token.
- Provider keys remain in Android secure storage / controlled process memory; never put secrets in source, logs, backups, CI artifacts or Notion.
- No silent billable provider fallback: cross-provider fallback requires both app policy and the request to opt in.
- Custom provider transports require HTTPS and public DNS answers, pin the selected IP, preserve the hostname for Host/SNI, disable redirects and bypass environment proxies.
- Backup archives contain SQLite and local file blobs but exclude provider keys and bearer tokens.
- MCP is not exposed by the embedded Android runtime. The runtime availability allowlist and regression test deliberately keep the MCP destination hidden until Android transport, scoped authorization, TLS, revocation and audit gates are implemented.
- A checksum sidecar from the same release host is not independent publisher authentication. PR #29 proposes a signed release manifest, but it is not yet merged into main.
- Android's package installer requires user approval on ordinary devices; silent self-installation is not promised.

## Release and acceptance state

- Main version: `0.1.14+15`.
- Main CI #995 passed on the earlier main baseline; PR #26's earlier full run #1000 also passed on its earlier candidate head. Newer exact-head CI remains required for each open branch.
- CI debug artifacts use `com.rhm.rhm_mobile.debug`; production uses `com.rhm.rhm_mobile`. A debug APK is not a production update.
- No stable production Release with verified signed manifest, APK/checksum assets and device update-in-place acceptance is confirmed.
- A green CI run does not replace testing on the actual Android phone: lifecycle/process death, provider keys and requests, SQLite/data persistence, Files, encrypted backup/restore, microphone permissions, voice quality and update-in-place all need device acceptance.

## Build and test

CI runs host Python integration tests, builds the ARM64 `pydantic-core` wheel, runs Flutter tests/analyze and Kotlin tests, then builds and validates the Android ARM64 Debug APK.

- [Notion specification implementation matrix](docs/NOTION_SPEC_IMPLEMENTATION_2026-12-17.md)
- [Verified project status](docs/STATUS.md)
- [Roadmap](docs/ROADMAP.md)
- [Android architecture](docs/ARCHITECTURE.md)
- [API contract](docs/API_CONTRACT.md)
- [Provider onboarding](docs/DYNAMIC_PROVIDER_ONBOARDING.md)
- [Backup and restore](docs/DATABASE_BACKUP_AND_RESTORE.md)
- [Automatic Android updates](docs/ANDROID_AUTO_UPDATES.md)
- [Release and signing](docs/RELEASE_AND_SIGNING.md)
