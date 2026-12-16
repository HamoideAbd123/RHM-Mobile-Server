# Android local FastAPI and Core integration

**Status:** Experimental integration slice; not a production release.  
**Mobile branch:** `feature/android-python-dependency-poc-v2`  
**Core source pin:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

## Purpose

This milestone replaces the earlier dependency-only probe with a user-started FastAPI/Uvicorn server embedded through Chaquopy. The server is bound only to `127.0.0.1`, uses a SQLite file under the Android app's private database directory, and exposes authenticated Core project, task and Memory services.

The normal Core `rhm/api/main.py`, `rhm/config.py`, and `rhm/db/session.py` are deliberately not imported. Their global settings and PostgreSQL-default engine creation remain untouched.

## Included Core slice

The Android source tree contains a small, explicit subset of the Core repository, pinned to the source commit above:

- `rhm/core/audit.py`
- `rhm/core/projects.py`
- `rhm/core/tasks.py`
- `rhm/core/memory.py`
- `rhm/db/base.py`
- `rhm/models/audit.py`
- `rhm/models/memory.py`
- `rhm/models/project.py`
- `rhm/models/task.py`
- `migrations/versions/0001_initial.py`
- `migrations/versions/0002_memory_quality.py`

The source pin is recorded at `mobile/android/python/RHM_CORE_SOURCE_SHA`. The selected source is vendored in the mobile repository so CI does not require cross-repository access to the private Core repository. No Core source file in the original repository is modified.

The Android database upgrades through the pinned Core revision `0002_memory_quality`. This applies `0001_initial` and the direct child `0002_memory_quality`, which adds Memory confidence, expiration and deduplication fields. It deliberately does not follow the parallel Conversations/Device migration branch yet; that branch will be integrated in the later Conversations milestone with its merge migration handled explicitly.

## Runtime design

1. Flutter calls the embedded-Python MethodChannel.
2. Kotlin starts Chaquopy on a background executor, creates a random 256-bit bearer token in process memory, and supplies the Android private database path.
3. Kotlin copies the pinned Alembic `env.py`, `0001_initial.py` and `0002_memory_quality.py` assets into the app's private `filesDir`. Alembic needs real filesystem paths; relying on Python source files packaged in the APK archive would not be safe.
4. Python creates an isolated SQLAlchemy SQLite engine, enables foreign keys, a 5-second busy timeout and WAL mode, then applies the migration chain through `0002_memory_quality`.
5. Uvicorn serves FastAPI on `127.0.0.1:8765` with the pure-Python `h11` HTTP implementation. The app does not request LAN binding, port forwarding or boot-time startup.
6. Flutter holds the bearer token in process memory and uses it for local API requests. It is not rendered in the UI or written into logs/preferences.

## API contract in this slice

| Method | Path | Authentication | Purpose |
| --- | --- | --- | --- |
| GET | `/health` | Local loopback only | Minimal liveness response |
| GET | `/api/v1/runtime` | Bearer | Runtime and migration revision |
| GET | `/api/v1/storage/health` | Bearer | SQLite read check |
| GET/POST | `/api/v1/projects` | Bearer | List/create projects |
| GET/POST | `/api/v1/tasks` | Bearer | List/create tasks |
| GET/POST | `/api/v1/memories` | Bearer | List/create saved memories |
| GET | `/api/v1/memories/search` | Bearer | Search non-expired memories |
| GET/PATCH/DELETE | `/api/v1/memories/{id}` | Bearer; DELETE additionally requires explicit confirmation | Retrieve, edit, and delete a memory |

Requests have bounded field lengths, strict Pydantic models (`extra=forbid`), and bounded result limits. The middleware rejects a non-loopback peer or a non-loopback Host. API routes other than `/health` require a constant-time bearer-token comparison.

## CI validation added

The mobile CI pipeline now:

- Verifies the recorded Core source pin and required vendored files.
- Installs host test dependencies and runs Python integration tests against temporary SQLite files.
- Starts a real Uvicorn server on an ephemeral loopback port, checks the public health route, confirms unauthenticated Core access is rejected, and verifies an authenticated runtime request.
- Exercises Core project creation, repeat-create idempotency, task creation/listing, and rejection of unknown project names.
- Exercises Memory creation, project scoping, deduplication, search, retrieval, update, confirmed deletion and invalid input against the actual pinned Core Memory service.
- Continues to build the Chaquopy ARM64 APK and run Flutter/Kotlin checks.

Host CI proves the Python service and HTTP boundary on Linux. It does not prove that Chaquopy can execute the server thread or load the compiled extension on a physical Android device.

## Explicit exclusions and remaining work

- Conversation/Chat routes, cloud AI provider calls, MCP, device pairing, notifications and background startup are still not integrated. Memory CRUD/search is the only new Core domain in this milestone.
- No PostgreSQL code or production Core database is changed.
- No persistent user database is migrated or touched by CI. Every Python test uses a disposable temporary SQLite database.
- The old Termux runtime code remains in the broader mobile application as legacy code; the new FastAPI button does not invoke it. Removing the legacy controls and monitoring path is a separate lifecycle cleanup step.
- Physical-device verification is still required: cold start, start/stop, API authentication, SQLite write/read persistence across process restart, and safe behavior when Android kills the application.

## Acceptance checklist

- [ ] Python integration tests pass in CI.
- [ ] ARM64 APK build and Flutter/Kotlin validation pass with the Core slice.
- [ ] Chaquopy FastAPI actually starts on the target phone.
- [ ] Local bearer-authenticated project/task round-trip succeeds on the phone.
- [ ] Local bearer-authenticated Memory create/search/update/delete round-trip succeeds on the phone.
- [ ] SQLite data persists across an app process restart on the phone.
- [ ] No service listens on Wi-Fi/LAN, and no automatic boot service is introduced.

