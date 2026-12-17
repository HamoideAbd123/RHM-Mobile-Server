# Android local FastAPI and Core integration

**Status:** Experimental integration slice; not a production release.  
**Current baseline:** `main` at `a106e00214637679513cb92e20108f78d2d82e39`  
**Proposed API-parity work:** `feature/runtime-api-parity-audit-2026-12-17` (not merged)  
**Core source pin:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

## Purpose

This milestone replaces the earlier dependency-only probe with a user-started FastAPI/Uvicorn server embedded through Chaquopy. The server is bound only to `127.0.0.1`, uses a SQLite file under the Android app's private database directory, and exposes authenticated Core project, task and Memory services, Conversation persistence/history, and Core ChatService message generation with streaming responses.

The normal Core `rhm/api/main.py` and `rhm/db/session.py` are deliberately not imported. The pinned Core `rhm/config.py` is used only for in-memory cloud-provider settings; no global Core database engine is created.

## Included Core slice

The Android source tree contains a small, explicit subset of the Core repository, pinned to the source commit above:

- `rhm/core/audit.py`
- `rhm/core/projects.py`
- `rhm/core/tasks.py`
- `rhm/core/memory.py`
- `rhm/core/chat.py`
- `rhm/core/context.py`
- `rhm/core/providers.py`
- `rhm/core/provider_registry.py` (Android cloud-only adaptation)
- `rhm/core/router.py` (Android cloud-only default routing adaptation)
- `rhm/config.py`
- `rhm/models/conversation.py`
- `rhm/db/base.py`
- `rhm/models/audit.py`
- `rhm/models/memory.py`
- `rhm/models/project.py`
- `rhm/models/task.py`
- `migrations/versions/0001_initial.py`
- `migrations/versions/0002_memory_quality.py`
- `migrations/versions/0002_conversations_preferences.py`

The source pin is recorded at `mobile/android/python/RHM_CORE_SOURCE_SHA`. The selected source is vendored in the mobile repository so CI does not require cross-repository access to the private Core repository. No Core source file in the original repository is modified.

The Android database upgrades through the Android-only revision `0005_conversation_project_scope`. It applies the two required sibling branches from `0001_initial`: `0002_memory_quality` and `0002_conversations_preferences`, then joins them through `0003_android_conversation_merge`. The Android merge intentionally excludes the upstream device-agent branch and does not create device/session/pairing tables. The next two revisions add Core-compatible message idempotency fields and conversation project scope. This is a narrow migration-graph adaptation; the separate Core repository and its migration history are not modified.

## Runtime design

1. Flutter calls the embedded-Python MethodChannel.
2. Kotlin starts Chaquopy on a background executor, creates a random 256-bit bearer token in process memory, and supplies the Android private database path.
3. Kotlin copies the Alembic `env.py` and complete Android migration version directory into the app's private `filesDir`. Alembic needs real filesystem paths; relying on Python source files packaged in the APK archive would not be safe.
4. Python creates an isolated SQLAlchemy SQLite engine, enables foreign keys, a 5-second busy timeout and WAL mode, then applies the selected migration graph through `0005_conversation_project_scope`.
5. Uvicorn serves FastAPI on `127.0.0.1:8765` with the pure-Python `h11` HTTP implementation. The app does not request LAN binding, port forwarding or boot-time startup.
6. Flutter holds the bearer token in process memory and uses it for local API requests. It is not rendered in the UI or written into logs/preferences.

## API contract in this slice

| Method | Path | Authentication | Purpose |
| --- | --- | --- | --- |
| GET | `/health` | Local loopback only | Minimal liveness response |
| GET | `/api/v1/runtime` | Bearer | Runtime and migration revision |
| GET | `/api/v1/storage/health` | Bearer | SQLite read check |
| GET/POST | `/api/v1/projects` | Bearer | List/create projects |
| GET | `/projects/{name}/context` and `/api/v1/projects/{name}/context` | Bearer | Core project context compiler: project summary, open tasks and active project memories. Added on the API-parity audit branch; unavailable on current `main` until merged. |
| GET/POST | `/api/v1/tasks` | Bearer | List/create tasks |
| PATCH | `/tasks/{id}` and `/api/v1/tasks/{id}` | Bearer | Validate task field updates, persist to SQLite, and record `task.updated` audit events. Added on the API-parity audit branch; unavailable on current `main` until merged. |
| GET/POST | `/api/v1/memories` | Bearer | List/create saved memories |
| GET | `/api/v1/memories/search` | Bearer | Search non-expired memories |
| GET/PATCH/DELETE | `/api/v1/memories/{id}` | Bearer; DELETE additionally requires explicit confirmation | Retrieve, edit, and delete a memory |
| GET/POST | `/conversations` and `/api/v1/conversations` | Bearer | List and create conversations |
| PATCH/DELETE | `/conversations/{id}` and versioned alias | Bearer; DELETE requires explicit confirmation | Rename and delete conversations |
| GET | `/conversations/{id}/messages` and versioned alias | Bearer | Read chronological message pages using an opaque cursor |
| POST | `/conversations/{id}/messages` and versioned alias | Bearer | Execute Core ChatService with request idempotency and project scope |
| POST | `/conversations/{id}/messages/stream` and versioned alias | Bearer | Stream Core ChatService deltas and persisted completion over SSE |
| GET | `/providers` and versioned alias | Bearer | Discover configured Gemini, DeepSeek and OpenAI cloud providers only |

Requests have bounded field lengths, strict Pydantic models (`extra=forbid`), and bounded result limits. The middleware rejects a non-loopback peer or a non-loopback Host. API routes other than `/health` require a constant-time bearer-token comparison. Android provider discovery excludes Ollama. Core ChatService, its history/context and memory injection, idempotency rules and project-scope validation are reused. Per-conversation in-process locks compensate for SQLite not implementing PostgreSQL row-level `SELECT FOR UPDATE`; separate conversations remain independently runnable. Provider keys are stored through Flutter's Android secure-storage boundary and passed through the private Kotlin/Python bridge when the embedded server is running. Python keeps them in memory and clears them when its store closes; they are not written to SQLite.

## CI validation added

The mobile CI pipeline now:

- Verifies the recorded Core source pin and required vendored files.
- Installs host test dependencies and runs Python integration tests against temporary SQLite files.
- Starts a real Uvicorn server on an ephemeral loopback port, checks the public health route, confirms unauthenticated Core access is rejected, and verifies an authenticated runtime request.
- Exercises Core project creation, repeat-create idempotency, task creation/listing, task status/priority patching with audit events, project-context aggregation, and rejection of unknown project names.
- Exercises Memory creation, project scoping, deduplication, search, retrieval, update, confirmed deletion and invalid input against the actual pinned Core Memory service.
- Exercises authenticated Conversations create/list/rename/delete, explicit delete confirmation, history pagination, invalid cursors, and conversation isolation against temporary SQLite databases.
- Exercises Core ChatService success with mocked provider adapters, durable user/assistant turns, request replay, idempotency conflicts, project-scope conflicts, streaming deltas/completion, and cloud-only provider discovery.
- Continues to build the Chaquopy ARM64 APK and run Flutter/Kotlin checks.

Host CI proves the Python service and HTTP boundary on Linux. It does not prove that Chaquopy can execute the server thread or load the compiled extension on a physical Android device.

## Explicit exclusions and remaining work

- The current `main` settings surface stores Gemini, DeepSeek and OpenAI keys through Android secure storage and passes them to the embedded Python runtime over a private MethodChannel. Dynamic custom-provider onboarding is proposed in Draft PR #17, which currently has a Flutter static-analysis failure. The app-level chat UI is connected to Core ChatService and SSE. CI uses mocked provider adapters; live provider authentication, billing/quota behavior and real network responses still require device testing with a user-supplied key.
- MCP, device pairing, notifications and background startup are not integrated into the embedded server.
- The generated APK no longer packages the legacy Termux controller, boot receiver, or foreground monitor service. Reference source files remain in the repository but are excluded from the build. The Android Activity/More navigation surfaces show only implemented embedded modules; full-server-only destinations remain available in the full RHM server deployment.
- No PostgreSQL code or production Core database is changed.
- No persistent user database is migrated or touched by CI. Every Python test uses a disposable temporary SQLite database.
- Physical-device verification is still required: cold start, start/stop, API authentication, SQLite write/read persistence across process restart, and safe behavior when Android kills the application.

## Acceptance checklist

- [x] Python integration tests pass in CI, including ChatService idempotency and SSE tests (host-side temporary SQLite databases).
- [ ] Flutter tests cover authenticated SSE turn completion, safe error handling, and Android embedded-module gating.
- [ ] ARM64 APK build and Flutter/Kotlin validation pass with the Core slice.
- [ ] Chaquopy FastAPI actually starts on the target phone.
- [ ] Local bearer-authenticated project/task round-trip succeeds on the phone (including project context and task status updates after the API-parity branch is merged).
- [ ] Local bearer-authenticated Memory create/search/update/delete round-trip succeeds on the phone.\n- [ ] Local bearer-authenticated Conversations create/list/rename/delete and paginated history round-trip succeeds on the phone.
- [ ] SQLite data persists across an app process restart on the phone.
- [ ] No service listens on Wi-Fi/LAN, and no automatic boot service is introduced.

