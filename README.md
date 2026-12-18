# RHM Mobile Server

RHM is a Flutter Android client with a Kotlin-hosted local runtime, FastAPI services, a pinned RHM Core slice, and an app-private SQLite database.

**Current main baseline:** `60220bf99bf23b5b03d888ee6f057dac57c16e84`  
**Application version:** `0.1.14+15`  
**Core source pin:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

## Android runtime architecture

```text
Flutter UI
   │ authenticated loopback HTTP + SSE
   ▼
Kotlin Android host / Chaquopy
   │ embedded Python in the app process
   ▼
FastAPI + Uvicorn (127.0.0.1:8765)
   │
   ├── pinned RHM Core: Projects / Tasks / Memory
   ├── Conversations / ChatService / streaming
   └── Gemini, DeepSeek, OpenAI and custom OpenAI-compatible providers

SQLite: Android app-private storage
```

SQLite is local to the Android app. The API binds only to `127.0.0.1`; it is not a LAN or public server. The runtime starts while the application is in use and is not a guaranteed 24/7 daemon. The target build does not depend on Termux, PRoot, Debian-in-Termux, PostgreSQL, Ollama or local-model inference.

The Android repository vendors only the required Core source subset. The Core repository itself is not modified.

## Implemented application areas

- **Chat and conversations:** persistent conversations, paginated history, Core ChatService, idempotent requests and SSE responses.
- **Projects and tasks:** create/list operations are in the current main baseline. Project context and task updates are added in the open API-parity work in [PR #21](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/21); they are not part of main until merged.
- **Memory:** create, read, search, update and confirmed deletion backed by the pinned Core service.
- **Cloud AI providers:** built-in Gemini, DeepSeek and OpenAI, plus dynamic custom OpenAI-compatible provider onboarding. Credentials are kept in Android secure storage and passed to the Python process through a private Kotlin MethodChannel; they are not stored in SQLite or returned by API routes.
- **Android app updates:** a dedicated Updates screen, automatic-check preference, manual checks, release notes, download progress, SHA-256 verification and Android installer handoff. Android still requires user confirmation to install.

Provider URL validation currently checks DNS answers before use, but transport-level IP pinning against DNS rebinding remains a security follow-up. Review [provider onboarding](docs/DYNAMIC_PROVIDER_ONBOARDING.md) before enabling untrusted custom endpoints.

## Build and test

Requirements: Flutter 3.47+, Dart 3.13+, Python 3.13, Rust, Java/Android SDK and Android ARM64 build tools.

From the repository root:

```bash
bash scripts/prepare_android_core_source.sh
bash scripts/build_android_pydantic_core_wheel.sh
bash scripts/prepare_android_project.sh

cd mobile/build/rhm_mobile
flutter pub get
flutter test --reporter expanded
flutter analyze
./gradlew :app:testDebugUnitTest
flutter build apk --debug --target-platform android-arm64
```

The preparation script refuses to overwrite an existing generated project directory. CI tests use mocked provider adapters and temporary SQLite databases; they do not call a user's provider account.

## Release and verification status

The signed production release workflow is merged, but the repository currently has no published stable Android release with the updater's required `app-release.apk` and `app-release.apk.sha256` assets. The only release currently listed is a draft prerelease with no assets. The release workflow requires four GitHub Actions secrets for the persistent signing keystore and passwords; never commit or paste those values into chat.

CI debug packages use `com.rhm.rhm_mobile.debug`; production packages use `com.rhm.rhm_mobile`. Android treats them as separate apps. Physical-device checks are still required for Chaquopy startup, SQLite persistence across process death, real provider requests, notifications, update installation and data-preserving production upgrades.

No user-facing encrypted database backup/restore workflow is currently verified. See [verified status](docs/STATUS.md), [API contract](docs/API_CONTRACT.md), and [architecture](docs/ARCHITECTURE.md).

## Security rules

Never commit provider keys, bearer tokens, keystores, signing passwords, production databases or private environment files. Do not expose the embedded API to Wi-Fi/LAN. Do not change the production application ID or signing identity as part of an update.
