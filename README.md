# RHM Mobile Server

RHM is a Flutter Android application with an embedded local FastAPI runtime, pinned RHM Core services, and app-private SQLite storage.

## Current Android architecture

```text
Flutter UI
   │ authenticated HTTP + SSE
   ▼
Kotlin / Chaquopy host
   │ CPython in the app process
   ▼
FastAPI + Uvicorn (127.0.0.1:8765)
   │
   ├── pinned RHM Core
   │     ├── Projects / Tasks
   │     ├── Memory
   │     └── Conversations / ChatService
   │
   └── app-private SQLite
          └── migrations through 0005_conversation_project_scope

Cloud AI providers: Gemini · DeepSeek · OpenAI · custom OpenAI-compatible endpoints
```

**Accepted deployment rules:** SQLite is local to the Android app; FastAPI listens only on loopback; Python runs inside the app through Chaquopy. The active Android build does not require Termux, PRoot, Debian userland, PostgreSQL, Ollama or an always-on boot service. The runtime is started while the app is in use and may be stopped by Android when the process is killed.

The source slice is pinned in `mobile/android/python/RHM_CORE_SOURCE_SHA`. The original `rhm-personal-ai-core` repository is not modified by this integration.

## Main branch status

Merged into `main` by 2026-12-17:
- PR [#17](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/17): dynamic cloud-provider onboarding, secure credential bridge, custom OpenAI-compatible provider discovery and management.
- PR [#18](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/18): signed Android production release workflow.
- PR [#19](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/19): automatic app-update settings and diagnostics.

The main branch contains authenticated Projects/Tasks listing and creation, Memory CRUD/search, Conversation CRUD and paginated history, Core ChatService message generation, SSE streaming, provider discovery, local runtime diagnostics and Android app-update checking.

## Proposed Notion-spec completion branch

The branch `feature/notion-spec-completion-2026-12-17` adds:
- Project context and project rename/archive/restore.
- Task editing, explicit-confirmation deletion, and auditable updates.
- Project rename propagation to existing conversation project scopes.
- Encrypted SQLite backup/restore using AES-256-GCM and PBKDF2-HMAC-SHA256, with integrity/schema validation and a private rollback copy.
- A Notion-to-code traceability matrix and implementation documentation.

These changes are **not merged or released**. See [PR #20](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/20) for the earlier API-parity subset and the new draft PR for the expanded implementation. Do not treat the backup UI or project/task lifecycle improvements as present in an installed APK until the implementation branch is reviewed, CI passes on the exact head, and a new signed release is published.

## Intentionally not exposed in the embedded Android runtime yet

Agent execution, Activity/Audit browsing, registered-device administration, notifications, MCP integrations, and Python/Next.js server-update operations are not mounted in the embedded FastAPI service. The Android navigation availability gate hides unsupported modules instead of showing non-functional screens.

The next implementation work is to add these capabilities safely through pinned Core services and Android-specific SQLite adapters, not to copy the full server API into the phone without its policy, persistence and authorization boundaries.

## Security and data handling

- The API binds to `127.0.0.1:8765`; non-loopback peers and Host values are rejected.
- Application routes require a per-process Bearer token held by the Kotlin/Flutter bridge, not in ordinary preferences.
- Provider API keys are stored through Android secure storage and supplied to Python through a private MethodChannel. Keys are not stored in SQLite or returned in API responses.
- Custom provider endpoints require HTTPS and are checked for public DNS answers. A DNS-rebinding time-of-check/time-of-use limitation remains until the transport pins the resolved IP.
- The updater downloads only the fixed repository's stable APK/checksum assets, validates SHA-256 and then opens Android's package installer. A normal personal Android app cannot silently install an update.
- Database backups exclude provider credentials and bearer tokens. Backup files require the user passphrase; the app does not store it.

## Build and test

Requirements: Flutter/Dart versions supported by the repository toolchain, Java 17, Android SDK/NDK, Python 3.13 and Rust for the ARM64 `pydantic-core` wheel.

From the repository root:

```bash
bash scripts/prepare_android_core_source.sh
bash scripts/build_android_pydantic_core_wheel.sh
bash scripts/prepare_android_project.sh

cd mobile/build/rhm_mobile
flutter pub get
flutter test
flutter analyze
./gradlew :app:testDebugUnitTest
flutter build apk --debug --target-platform android-arm64
```

The CI workflow also validates the Python FastAPI/SQLite slice, generates the Android ARM64 `pydantic-core` wheel, runs Kotlin unit tests and packages a debug APK. A green CI run does not replace physical-device acceptance for Chaquopy startup, live providers, Android storage, or update-in-place behavior.

## Core documentation

- [Notion specification implementation matrix](docs/NOTION_SPEC_IMPLEMENTATION_2026-12-17.md)
- [Encrypted database backup/restore](docs/DATABASE_BACKUP_AND_RESTORE.md)
- [Android architecture](docs/ARCHITECTURE.md)
- [Current implementation status](docs/STATUS.md)
- [Embedded Android API contract](docs/API_CONTRACT.md)
- [Local FastAPI/Core integration](docs/ANDROID_LOCAL_FASTAPI_CORE_INTEGRATION.md)
- [Automatic Android updates](docs/ANDROID_AUTO_UPDATES.md)
- [Dynamic cloud-provider onboarding](docs/DYNAMIC_PROVIDER_ONBOARDING.md)
