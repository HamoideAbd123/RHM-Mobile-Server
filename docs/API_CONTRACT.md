# Embedded Android API contract

**Base URL:** `http://127.0.0.1:8765`  
**Listener:** loopback only. Do not expose this server on Wi-Fi/LAN or a public interface.  
**Authentication:** all application routes require the process-local Bearer token issued by Kotlin, except the minimal `GET /health` liveness route. Loopback peer and Host validation applies to every route.

## System and readiness

| Method | Path | Purpose |
|---|---|---|
| GET | `/health` | Minimal loopback liveness response. |
| GET | `/mobile/health` | Authenticated local readiness check used by Flutter. |
| GET | `/api/v1/runtime` | Python/FastAPI/Uvicorn runtime details and active Core schema revision. |
| GET | `/api/v1/storage/health` | Read-only SQLite health check. |

## Core application routes

| Capability | Method and path | Status |
|---|---|---|
| Projects | `GET/POST /projects`, `GET/POST /api/v1/projects` | Merged baseline: list and create. |
| Project context | `GET /projects/{project_name}/context`, versioned alias | Proposed in the Notion-spec branch; invokes Core's project-context compiler. |
| Project update | `PATCH /projects/{project_id}`, versioned alias | Proposed in the Notion-spec branch; rename, description update/clear and active/archive status. Rename cascades to existing conversation project-name scopes. |
| Tasks | `GET/POST /tasks`, `GET/POST /api/v1/tasks` | Merged baseline: list and create. |
| Task update | `PATCH /tasks/{task_id}`, versioned alias | Proposed in the Notion-spec branch; title, description (including explicit null), status and priority. |
| Task delete | `DELETE /tasks/{task_id}`, versioned alias | Proposed in the Notion-spec branch; JSON body requires `{"confirm": true}`. |
| Memory | `GET/POST /memories`, `GET /memories/search`, `GET/PATCH/DELETE /memories/{memory_id}` and versioned aliases | Merged baseline; delete requires explicit confirmation. |
| Conversations | `GET/POST /conversations`, `PATCH/DELETE /conversations/{conversation_id}` and versioned aliases | Merged baseline; delete requires explicit confirmation. |
| Message history | `GET /conversations/{conversation_id}/messages` and versioned alias | Cursor-paginated chronological history. |
| Chat | `POST /conversations/{conversation_id}/messages` and versioned alias | Core ChatService; idempotent request ID, immutable project scope and persisted user/assistant messages. |
| Chat stream | `POST /conversations/{conversation_id}/messages/stream` and versioned alias | Server-sent event deltas and persisted completion. |
| Provider discovery | `GET /providers`, `GET /api/v1/providers` | Gemini, DeepSeek, OpenAI and configured custom OpenAI-compatible providers. |

FastAPI/Pydantic models reject unknown fields and enforce bounded input lengths and list limits. Keep Dart DTOs and endpoint tests aligned with the server request/response models; do not duplicate Core business rules in Flutter.

## Project and task rules

- Project IDs and task IDs are UUID strings.
- Project names are unique. A duplicate project name update returns HTTP 409.
- Project status is limited to `active` or `archived`.
- Task status is limited to `open`, `in_progress`, `done` or `cancelled`.
- Task priority is limited to `low`, `normal`, `high` or `urgent`.
- An empty PATCH returns HTTP 422. Unknown IDs return HTTP 404.
- Task deletion is irreversible at the UI level and requires explicit confirmation in the API payload.
- Project rename preserves existing conversation scope by updating matching `Conversation.project_name` values in the same SQLite transaction.
- The pinned Core Task model does not have due date, dependency, assignment or recurrence fields. These are not accepted by the Android API.

## Provider configuration

Provider secrets do not travel through ordinary FastAPI JSON routes. Flutter stores keys in Android secure storage and supplies them to the Python process through a private Kotlin MethodChannel. Python retains keys in memory only. Provider responses, diagnostics and audit payloads must never include keys.

Custom providers currently implement OpenAI-compatible `GET /models` and `POST /chat/completions`. The custom base URL must use HTTPS. Redirects are disabled, and DNS answers are checked for non-global addresses. Since the HTTP transport does not pin the checked IP, a DNS-rebinding time-of-check/time-of-use limitation remains documented.

Cloud fallback is opt-in. A provider authentication error, rate limit, quota failure or network error must not silently trigger a second billable provider.

## Native local database backup

Backup and restore are native MethodChannel operations, not public FastAPI endpoints:
- `exportDatabaseBackup`
- `restoreDatabaseBackup`

The native layer stops the embedded server before the snapshot/restore operation, encrypts with AES-256-GCM and PBKDF2-HMAC-SHA256, writes encrypted files to Android Downloads, and only accepts selected files materialized in the app cache. Python validates SQLite integrity and supported migration revision before replacement. A previous DB recovery snapshot is retained in app-private storage.

See [Database backup and restore](DATABASE_BACKUP_AND_RESTORE.md).

## Explicitly not provided by the embedded Android API

No routes are currently mounted for Agent execution, Activity/Audit browsing, device administration, Notifications, MCP server/tools/resources/prompts, local file repository, or Python/Next.js server updates. Legacy client classes or full-server API contracts do not make these operations available from the embedded Android runtime. Keep these navigation destinations hidden until their services, schemas, authorization, persistence, confirmation policy, and integration tests are ported.

## Transport and lifecycle boundary

FastAPI binds to `127.0.0.1:8765` and runs while the app is in use. It is not a 24/7 service. Android can kill the process. The app-private SQLite database is normally retained across app process restarts but is removed by uninstall/clear-data unless separately backed up.

Remote access needs a separately designed HTTPS and device-authentication architecture. Never relax loopback enforcement to make the app connect over LAN.
