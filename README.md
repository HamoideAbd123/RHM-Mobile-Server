# RHM Mobile Server

RHM is an Android application with an embedded local runtime: Flutter UI, Kotlin lifecycle/secure bridges, Chaquopy-hosted CPython, loopback FastAPI, app-private SQLite, and cloud AI providers.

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

Main currently points to `2a2d80ffe9f4b33f8bef092e21898288d3a32cf6` and declares app version `0.1.14+15`.

Merged implementation includes:

- Embedded Kotlin/Chaquopy runtime, authenticated loopback FastAPI and app-private SQLite (PR #16).
- Dynamic cloud-provider onboarding, secure credential bridge and custom OpenAI-compatible provider support (PR #17).
- Production Android release workflow and signing checks (PR #18).
- In-app update discovery, diagnostics, download verification and Android installer handoff (PR #19).
- Project context and audited Task PATCH/API parity (PR #21).
- Project rename/archive/restore, confirmed task deletion, Activity feed, private Files, encrypted app backup/restore and Agent control-plane records (PR #22).
- Documentation/architecture synchronization (PR #23).
- Conservative provider/model capability registry, provider-declared model metadata, explicit fallback opt-in and timeout/error contract (PR #24).

The merged app contains Conversations/Chat/SSE, Memory, Projects/Tasks, Activity, local Files, encrypted Backup/Restore and provider management. Its Android Chat Completions adapter exposes text chat and SSE only; model metadata is informational and does not authorize adapter capabilities.

## Active Agent execution candidate

PR [#26](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/26) rebases the first Android read-only Agent runtime onto the current Provider Gateway baseline. It is not merged. It permits one freshly confirmed, fixed `project.context` read-only operation followed by one cloud summary. The candidate includes one-use authorization, project grant revalidation, bounded provider timeout, run lifecycle/recovery and project-only provider context.

It is **not** general AgentLoop, LLM-selected tools, MCP, shell access, file mutation, multi-agent scheduling or background automation. PR #25 is the earlier pre-Provider-Gateway branch and is superseded by the reconciled PR #26 candidate.

## Release and test state

- App version in main: `0.1.14+15`.
- Main CI run [#995](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50259241220) passed Python/FastAPI/SQLite, Flutter tests and analysis, Kotlin tests, ARM64 packaging, package identity and artifact upload.
- PR #26 exact-head CI run [#996](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50352896817) is the candidate validation gate; its result must be checked on the exact head before merge.
- The CI artifact is a Debug APK with package ID `com.rhm.rhm_mobile.debug`; it is not a production update and cannot replace `com.rhm.rhm_mobile`.
- No stable production Release with verified APK/checksum assets is currently confirmed. Do not create a stable tag until physical-device acceptance and production signing continuity are proven.

A green CI run does not replace testing on the actual Android phone: lifecycle/process death, provider keys and requests, SQLite/data persistence, Files, encrypted backup/restore, voice permissions, and update-in-place all need device acceptance.

## Security boundaries

- FastAPI binds to loopback only and application routes require a process-local bearer token.
- Provider keys remain in Android secure storage / controlled process memory; never put secrets in source, logs, backups, CI artifacts or Notion.
- No silent billable provider fallback: cross-provider fallback requires both app policy and the request to opt in.
- Custom provider transports require HTTPS and public DNS answers, pin the selected IP, preserve the hostname for Host/SNI, disable redirects and bypass environment proxies.
- Backup archives contain SQLite and local file blobs but exclude provider keys and bearer tokens.
- SHA-256 from the same release source is an integrity check, not independent publisher authentication. A signed release manifest remains a hardening task.
- Android's package installer requires user approval on ordinary devices; silent self-installation is not promised.

## Build and test

See the repository workflow and scripts for the supported toolchain. CI runs host Python integration tests, builds the ARM64 `pydantic-core` wheel, runs Flutter tests/analyze and Kotlin tests, then builds and validates the Android ARM64 Debug APK.

- [Notion specification implementation matrix](docs/NOTION_SPEC_IMPLEMENTATION_2026-12-17.md)
- [Verified project status](docs/STATUS.md)
- [Roadmap](docs/ROADMAP.md)
- [Android architecture](docs/ARCHITECTURE.md)
- [API contract](docs/API_CONTRACT.md)
- [Provider onboarding](docs/DYNAMIC_PROVIDER_ONBOARDING.md)
- [Backup and restore](docs/DATABASE_BACKUP_AND_RESTORE.md)
- [Automatic Android updates](docs/ANDROID_AUTO_UPDATES.md)
- [Release and signing](docs/RELEASE_AND_SIGNING.md)
