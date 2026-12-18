# RHM Android architecture

**Current main baseline:** `60220bf99bf23b5b03d888ee6f057dac57c16e84` (2026-12-17).  
**API parity follow-up:** [PR #21](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/21), not merged. This describes the embedded Android app, not historical Termux deployment.

## 1. Application boundary

RHM Mobile is a Flutter Android application with an embedded local runtime. It does not use a separate PostgreSQL service or a Termux-managed Python supervisor in the active Android flow.

| Layer | Responsibility |
|---|---|
| Flutter | Chat, conversations, projects, tasks, Memory, provider settings, voice and app-update screen |
| Kotlin | Android lifecycle, Chaquopy host, private MethodChannel, bearer-token and secure-storage boundary |
| Python / Chaquopy | Embedded FastAPI/Uvicorn and narrow pinned RHM Core service slice |
| SQLite | Persistent app-private database |
| Cloud providers | Gemini, DeepSeek, OpenAI and custom OpenAI-compatible endpoints |

## 2. Runtime data flow

```text
Flutter
  │ authenticated HTTP + SSE
  ▼
127.0.0.1:8765
FastAPI + Uvicorn
  │
  ├── Core Projects / Tasks / Memory
  ├── Conversations / ChatService
  └── Cloud provider adapters and dynamic provider registry

SQLite: app-private database directory
```

The API binds only to `127.0.0.1`. Application routes require a random Bearer token generated and held by the Kotlin host. Peer and Host checks reject non-loopback access. The embedded server runs while the app/runtime is in use; Android may terminate the process, so this is not a guaranteed 24/7 daemon or boot-persistent server.

## 3. Core integration boundary

The mobile repository vendors a deliberately narrow RHM Core subset pinned to:

`fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

The source pin is recorded in `mobile/android/python/RHM_CORE_SOURCE_SHA`. Android uses an isolated SQLAlchemy SQLite engine/session factory and imports selected Core services; it does not initialize the normal Core API entry point or PostgreSQL database session. The separate Core repository is not modified.

Included functionality: Projects, Tasks, Memory, Conversations, ChatService, context compilation, provider discovery and audit events needed by the Android adapters. Migration history is pinned and deliberately constrained; never upgrade to Alembic `head` blindly.

## 4. Chat and persistence

Conversation endpoints provide create/list/rename/delete, paginated message history and chat generation. Core ChatService retains idempotency and project-scope behavior. SSE streams partial deltas and a persisted completion. Per-conversation locks serialize operations where SQLite lacks PostgreSQL row-level `SELECT FOR UPDATE` semantics. Database transactions must remain short and must not be held while waiting for cloud providers.

## 5. Provider credentials and dynamic providers

Built-in Gemini, DeepSeek and OpenAI providers are available. Dynamic onboarding supports custom OpenAI-compatible provider profiles, model discovery and key rotation/removal flows. The Android key path is:

1. The user enters a key in Flutter settings.
2. Android secure storage holds the key.
3. The private Kotlin MethodChannel passes it to the embedded Python process when needed.
4. Python retains it only in process memory for provider discovery and ChatService.

Keys are not stored in SQLite, returned through API routes, written into logs, or embedded in the APK. CI uses fake adapters, not live provider accounts. Custom URL checks include DNS validation, but the resolved address is not yet pinned in the HTTP transport; DNS-rebinding resistance remains a security follow-up.

## 6. App update flow

The dedicated Updates screen exposes installed version/package information, automatic-check preference, manual check status, release notes, download progress and notification testing. Automatic discovery runs through foreground checks and periodic Android work, subject to Android scheduling and battery policy. APK size/checksum are verified before the Android installer is opened. Android requires user confirmation; silent installation is not promised.

The production release workflow signs `com.rhm.rhm_mobile` with a persistent keystore supplied by Actions secrets. CI debug builds use `com.rhm.rhm_mobile.debug`; they are separate Android applications. A stable signed release with `app-release.apk` and `app-release.apk.sha256` is still required before the updater can distribute a production update.

## 7. SQLite policy

- Database path: Android app-private storage.
- Foreign keys enabled; WAL journaling enabled.
- Busy timeout: 5 seconds; synchronous mode: NORMAL.
- Migrations are copied to app-private files for Alembic.
- CI tests use disposable temporary databases.
- Never modify a production database or introduce PostgreSQL as an Android runtime dependency.

## 8. Validation and remaining gates

CI on the merged update-settings PR passed Flutter tests/analyze, Kotlin tests and ARM64 debug packaging. The merged provider-onboarding PR's last run failed Flutter static analysis on three async BuildContext findings; PR #21 adds mounted guards and its exact latest CI must pass before those fixes are considered verified.

CI does not prove Chaquopy startup on a physical phone, SQLite durability after process death, real provider authentication/billing, notification delivery or signed update-in-place behavior. These require physical-device acceptance. No user-facing encrypted backup/restore workflow is currently verified.

## 9. Embedded scope exclusions

Agent execution, Audit browsing, Devices administration, Notifications, MCP server/tool management and Python/Next.js server updates are not part of the embedded Android service. They must remain hidden until intentionally ported with appropriate Core services, SQLite-compatible persistence, authorization, Flutter contracts and acceptance tests.
