# RHM Mobile Server

RHM is a standalone Android application with an embedded local runtime: Flutter UI, Kotlin lifecycle and secure platform bridges, Chaquopy-hosted CPython, loopback FastAPI, app-private SQLite and file blobs, and cloud AI providers.

## UI design system

RHM's UI design contract is documented in [`DESIGN.md`](DESIGN.md). The upstream [Awesome DESIGN.md collection](https://github.com/VoltAgent/awesome-design-md) is a design research reference; RHM retains its own visual identity and Flutter theme as the implementation source of truth. See [`docs/DESIGN_SYSTEM_REFERENCE.md`](docs/DESIGN_SYSTEM_REFERENCE.md) for attribution, licensing notes, and the adoption workflow.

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

The Android MVP does not require Termux, PRoot, Debian userland, PostgreSQL, a laptop, LAN exposure, local Ollama inference, a boot receiver, or an always-on/24×7 server. Android may stop the application process; the runtime follows the app/process lifecycle.

The pinned Core source is recorded in `mobile/android/python/RHM_CORE_SOURCE_SHA`. This repository does not modify the separate RHM Core repository or an existing PostgreSQL installation.

## Verified implementation

The latest main commit is `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`, including merged PR #60 for full-restore scope disclosure and consistent native passphrase validation. Exact-head post-merge CI [#50530766094](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50530766094) passed both jobs: Python static analysis, FastAPI/SQLite and signed-release checks, Flutter tests and analysis, Kotlin tests, and the Android ARM64 Debug APK/package-identity checks. CI uploaded Debug artifact `rhm-mobile-android-arm64-debug` (artifact ID `17327072555`, 89,083,414 bytes; archive digest `sha256:5dd33bcc1421c2f358d82bca3d9493a30fc59ef60642befe063522ce9f9ea7d4`). The app version remains `0.1.14+15`; no production tag, version bump, or production release was created.

Merged implementation includes:

- Embedded Kotlin/Chaquopy runtime, authenticated loopback FastAPI and app-private SQLite.
- Projects, Tasks, Memory, Conversations, Chat/SSE, Activity, local Files and encrypted full-app Backup/Restore.
- Dynamic Gemini, OpenAI and DeepSeek onboarding, Android secure credential storage and custom OpenAI-compatible profiles with validated DNS/IP pinning (PR #22).
- Chat/SSE cancellation and push-to-talk voice (PR #40). Push-to-talk is not full-duplex Realtime/VAD/WebRTC.
- Agent v1 (PR #26): one freshly confirmed, fixed read-only `project.context` action followed by one cloud summary. It is not a general AgentLoop or MCP runtime.
- Signed Android update manifest, redirect-hop validation, package/version/hash checks and signer-lineage preflight (PR #44).
- Seeded SQLite migration data-preservation tests from both sibling Alembic branch heads (PR #46).
- Agent project-context isolation and no-open-transaction provider submission (PR #47).
- Safe provider-key format hints, with ambiguous keys requiring explicit provider selection (PR #48).
- Backup/restore validation requiring exactly one supported Alembic revision (PR #49).
- Cloud-only Android provider discovery/routing; Ollama is excluded (PR #50).
- Pinned Python static analysis for Android-owned code and undefined-name checks for the pinned Core slice (PR #51).

See [docs/STATUS.md](docs/STATUS.md), [the Notion specification implementation matrix](docs/NOTION_SPEC_IMPLEMENTATION_2026-12-17.md), [the roadmap](docs/ROADMAP.md) and [the comprehensive audit](docs/COMPREHENSIVE_APP_AUDIT_2026-12-17.md) for the evidence-based state and remaining acceptance gates.


## Project and task cursor pagination — AUD-011 (merged)

PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) is merged into `main` as `10bbcea2d4edd819c0bdedf789bb126281ec619c`. It adds authenticated cursor-paginated project/task endpoints and Flutter “load more” controls without changing legacy array endpoints. Stable `(created_at, id)` ordering, strict opaque-cursor validation, bounded page sizes, refresh/filter race handling, and UTF-8 Arabic test fixtures are covered. Candidate-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) passed both Python static analysis and the full Flutter/Android ARM64 pipeline, including Kotlin tests, Debug APK package/permission verification and artifact upload. Main merge CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) passed all jobs.

## Voice privacy disclosure — AUD-023 (merged; device acceptance open)

The Android speech-recognition setting now explicitly requests local processing instead of claiming guaranteed offline recognition. Chat status and Voice Diagnostics explain that selecting a locale or initializing the Android recognition service does not prove that microphone audio stayed on-device. PR #57 is merged as `1f3a08d5c4bef4be5a049401b21f24ee750ddfac`. This is a UX/privacy correction only; the Android 10 target-phone test with network disabled remains required, and no offline language-pack support is claimed.

## Remaining acceptance and release gates

Passing CI does not prove physical-device acceptance. The outstanding requirements include runtime cold start/process death/restart and resource behavior; live-provider add/test/rotate/delete and invalid-key/quota/network tests; chat cancellation and Arabic/Sudanese voice behavior; Memory/project/conversation isolation; file operations and low-storage behavior; encrypted backup/restore failure and recovery drills; Agent grant revocation and interrupted-run recovery; and signed update-in-place on the target phone with existing data preserved.

Production package ID is `com.rhm.rhm_mobile`; CI Debug package ID is `com.rhm.rhm_mobile.debug`. A Debug APK is not a production update. Do not publish a stable release tag until the original protected signing identity is confirmed and a physical update-in-place test proves that SQLite, file blobs, secure provider credentials and preferences are preserved. Android's package installer requires user approval; silent installation is not promised.

## Security boundaries

- FastAPI binds only to `127.0.0.1:8765`; application routes require a process-local bearer token.
- Provider keys remain in Android secure storage / controlled process memory. Never place secrets in source, logs, backups, CI artifacts or Notion.
- Cross-provider fallback is not silent; it requires explicit policy and request opt-in.
- Custom provider endpoints require HTTPS, public DNS validation and IP pinning, preserve Host/SNI, disable redirects and bypass environment proxies.
- Encrypted backup archives include SQLite and local file blobs but exclude provider keys and bearer tokens.
- SHA-256 verifies downloaded asset integrity; publisher authenticity is provided by the signed release manifest and signer continuity checks, not by a checksum alone.

## Build and test

See [`.github/workflows/mobile-ci.yml`](.github/workflows/mobile-ci.yml) and repository scripts for the supported toolchain. CI runs host Python integration tests, builds the ARM64 `pydantic-core` wheel, runs Flutter tests and analysis, Kotlin tests, then builds and validates the Android ARM64 Debug APK.

- [Android architecture](docs/ARCHITECTURE.md)
- [API contract](docs/API_CONTRACT.md)
- [Provider onboarding](docs/DYNAMIC_PROVIDER_ONBOARDING.md)
- [Backup and restore](docs/DATABASE_BACKUP_AND_RESTORE.md)
- [Automatic Android updates](docs/ANDROID_AUTO_UPDATES.md)
- [Release and signing](docs/RELEASE_AND_SIGNING.md)

## Development phase register

The Android delivery phases, verified implementation, outstanding device acceptance, signing and release gates are maintained in [docs/DEVELOPMENT_PHASES.md](docs/DEVELOPMENT_PHASES.md). Keep it synchronized with [docs/STATUS.md](docs/STATUS.md), [docs/ROADMAP.md](docs/ROADMAP.md), and the Notion execution plan.
