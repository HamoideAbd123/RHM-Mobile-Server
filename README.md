# RHM Mobile Server

RHM Android client and embedded local runtime integration. The current `main` baseline includes the embedded FastAPI/SQLite runtime and release pipeline (baseline commit `a106e00214637679513cb92e20108f78d2d82e39`). Current follow-up work is tracked separately in Draft PRs [#17](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/17), [#19](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/19), and this API-parity audit branch; none of those changes should be treated as shipped until merged and released.

## Active Android architecture

The Android app contains the Flutter UI, an embedded Python runtime hosted by Kotlin/Chaquopy, the local FastAPI server, and an app-private SQLite database.

```text
Flutter UI
   │ authenticated loopback HTTP + SSE
   ▼
Kotlin / Chaquopy host
   │ Python in the app process
   ▼
FastAPI + Uvicorn (127.0.0.1:8765)
   │
   ├── pinned RHM Core services
   │     ├── Projects / Tasks
   │     ├── Memory
   │     └── Conversations / ChatService
   │
   └── SQLite (Android app-private database)

Cloud model providers: Gemini · DeepSeek · OpenAI
```

**Runtime decisions:** SQLite is local to the app; FastAPI is loopback-only; no Termux, PRoot, PostgreSQL service, local Ollama or boot-time service is used by the active Android build. The server is started while the app is in use. Android may stop the app process, so this is not a 24/7 service guarantee.

The Android repository vendors a narrow Core source subset pinned to `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`. Its origin is recorded in `mobile/android/python/RHM_CORE_SOURCE_SHA`. The original Core repository is not modified by this integration.

## Implemented API surface

The embedded API provides authenticated Projects, Tasks, Memory, Conversation CRUD/history, ChatService message generation, SSE streaming, and cloud-provider discovery. Conversation request IDs are idempotent; the conversation project scope is immutable after it is initialized; per-conversation serialization compensates for SQLite not implementing PostgreSQL row-level locks.

Provider keys for the built-in Gemini, DeepSeek and OpenAI providers are entered in Flutter Settings, stored with Android secure storage and passed to Python over a private Kotlin MethodChannel. They remain in Python process memory only, not SQLite or API responses. Custom OpenAI-compatible provider onboarding is proposed separately in Draft PR [#17](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/17) and is not part of the current `main` build.

See [embedded FastAPI/Core integration](docs/ANDROID_LOCAL_FASTAPI_CORE_INTEGRATION.md), [current architecture](docs/ARCHITECTURE.md), and [automatic Android updates](docs/ANDROID_AUTO_UPDATES.md).

## Build and test

Requirements: Flutter 3.47+, Dart 3.13+, Python 3.13, Rust, Java/Android SDK, and the Android ARM64 build tools.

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

The build script creates the Android CPython 3.13 / API 24 / ARM64 `pydantic-core` wheel required by Chaquopy. The preparation script deliberately refuses to overwrite an existing generated project directory; remove or move that directory yourself before rerunning it.

GitHub Actions performs the same Python integration tests, ARM64 wheel build, Flutter tests/analysis, Kotlin tests, and debug APK build. The uploaded debug APK uses package ID `com.rhm.rhm_mobile.debug`; it is not a production update.

## What is not yet verified

- A successful complete ARM64 APK build for the latest branch head.
- Installation and cold-start testing on a physical Android phone.
- Real cloud provider requests using user-provided API keys, including provider billing/quota behavior.
- SQLite persistence after Android process termination and app update.
- Signed production release and data-preserving update installation.

CI uses mocked providers and temporary SQLite databases. It does not contact a user's AI account or modify production data.

## Legacy material

Older Termux/PRoot scripts and runtime source files remain in the repository as historical/reference material. They are not copied into the generated Android APK and are not part of the active startup path. See [legacy Termux notes](docs/TERMUX_INTEGRATION.md) before using any old instructions.

## Release and security

Never commit provider keys, bearer tokens, signing keys, production database files or private environment files. Keep the production application ID and existing signing identity unchanged when a release pipeline is restored. The Draft PR must pass CI and physical-device acceptance before it is considered release-ready.
