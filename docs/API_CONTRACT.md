# Embedded Android API contract

**Base URL:** `http://127.0.0.1:8765`  
**Listener:** loopback only. Do not expose this server on Wi-Fi/LAN or a public interface.  
**Authentication:** all application routes require the process-local Bearer token issued by Kotlin, except the minimal `GET /health` liveness route. Loopback peer and Host validation applies to every route.

**Implementation status:** routes marked *proposed* exist only on `feature/notion-spec-completion-2026-12-17`. They are not in `main` or in an installed APK until reviewed, merged and released.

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
| Project cursor page | `GET /projects/page`, `GET /api/v1/projects/page` | Merged in PR #54: stable keyset pagination by `created_at DESC, id DESC`; `limit` 1–100 and opaque `before` cursor. Requires local bearer authentication. Legacy list response remains an array. |
| Project context | `GET /projects/{project_name}/context` and versioned alias | Implemented in Android: invokes Core's project-context compiler. |
| Project update | `PATCH /projects/{project_id}` and versioned alias | Implemented in Android: rename, description update/clear and active/archive status. Rename updates existing conversation project scopes. |
| Tasks | `GET/POST /tasks`, `GET/POST /api/v1/tasks` | Merged baseline: list and create. |
| Task cursor page | `GET /tasks/page`, `GET /api/v1/tasks/page` | Merged in PR #54: stable keyset pagination by `created_at DESC, id DESC`, optional `project_name` filter, `limit` 1–100 and opaque `before` cursor. Requires local bearer authentication. Legacy list response remains an array. |
| Task update | `PATCH /tasks/{task_id}` and versioned alias | Implemented in Android: title, description (including explicit null), status and priority. |
| Task delete | `DELETE /tasks/{task_id}` and versioned alias | Implemented in Android: JSON body requires `{"confirm": true}`. |
| Memory | `GET/POST /memories`, `GET /memories/search`, `GET/PATCH/DELETE /memories/{memory_id}` and versioned aliases | Merged baseline; delete requires explicit confirmation. |
| Conversations | `GET/POST /conversations`, `PATCH/DELETE /conversations/{conversation_id}` and versioned aliases | Merged baseline; delete requires explicit confirmation. |
| Message history | `GET /conversations/{conversation_id}/messages` and versioned alias | Cursor-paginated chronological history. |
| Chat | `POST /conversations/{conversation_id}/messages` and versioned alias | Core ChatService; idempotent request ID, immutable project scope and persisted user/assistant messages. |
| Chat stream | `POST /conversations/{conversation_id}/messages/stream` and versioned alias | Server-sent event deltas and persisted completion. Provider failures produce an `event: error` with a safe localized detail; authentication, quota/rate limit, timeout, network, provider outage and invalid protocol responses are distinguished without exposing keys or provider payloads. |
| Provider discovery | `GET /providers`, `GET /api/v1/providers` | Gemini, DeepSeek, OpenAI and configured custom OpenAI-compatible providers. |
| Activity feed | `GET /activity`, `GET /api/v1/activity` | Implemented in Android: bounded pagination and optional `event_type` / `entity_type` filters; sensitive payload fields are redacted. |

## Local files

| Method | Path | Purpose |
|---|---|---|
| POST | `/files` | Upload file bytes. `Content-Type` must be PDF, plain text, PNG, JPEG or WebP. `X-RHM-File-Name` is a percent-encoded UTF-8 name; optional `X-RHM-Project-Id` associates the file with a project. |
| GET | `/files` | List files; optional `project_id`, `limit` (1–100), and `offset`. |
| GET | `/files/{file_id}` | Read file metadata. |
| GET | `/files/{file_id}/content` | Download file bytes after rechecking the stored SHA-256. |
| DELETE | `/files/{file_id}` | Delete metadata and blob; JSON body requires `{"confirm": true}`. |

The file repository uses generated opaque storage keys inside the app-private `rhm_files` directory. Original filenames are metadata only and never filesystem paths. Uploads are limited to 10 MiB per file, a strict allowlist of extensions and media types, file-signature checks and UTF-8 validation. HTML, SVG, scripts and executable types are rejected. The Flutter screen offers text and image previews; PDF opening uses the Android-installed document viewer.

## Agent planning, approvals and Android read-only execution v1

| Method | Path | Purpose |
|---|---|---|
| GET/POST | `/agents` | List/create owner-scoped agent profiles. |
| PATCH | `/agents/{agent_id}/enabled` | Enable/disable a profile. |
| GET/POST/DELETE | `/agents/{agent_id}/projects/{project_id}/grant` | Read or change an explicit project grant. Mutations require confirmation. |
| GET/POST | `/agent-plans` | List/create a bounded multi-agent DAG definition; it is not executed. |
| GET | `/agent-plans/{plan_id}` | Read a saved plan. |
| GET/POST | `/agent-runs` | List/create a planned run. |
| GET | `/agent-runs/{run_id}` | Read run state and safe result/error metadata. |
| POST | `/agent-runs/{run_id}/execute` | Execute one explicitly confirmed, fixed `project.context` read-only operation, then one cloud summary completion. Body: `{"confirm": true}`; additional fields are rejected. |
| POST | `/agent-runs/{run_id}/cancel` | Cancel a planned or running read-only run; requires `confirm: true`. Cancellation is cooperative between stages. |
| GET/POST | `/agent-approvals` | List/create a human review record. |
| POST | `/agent-approvals/{approval_id}/decision` | Persist `approved`, `rejected` or `cancelled` decision with `confirm: true`. |

### Execution constraints

Android v1 is not the general Core AgentLoop. The server hard-codes one read-only tool (`project.context`) and never accepts a tool identifier or tool arguments from the client. At run start and immediately before tool dispatch, it revalidates the local owner, project, enabled profile, project grant, and capability/tool intersection (`project.read` / `project.context`). The Core Tool Registry and Tool Gateway enforce the read-only risk and allowlist.

Only one run may be active. Provider execution uses the selected cloud provider/model, disables cross-provider fallback, and bounds the request timeout to 120 seconds. Startup recovery marks interrupted active runs as failed rather than retrying a potentially billable provider call. A user must confirm each run; an earlier approval record is not an execution token.

No MCP, shell, file mutation, task/project/memory write, device action, arbitrary HTTP call, LLM-selected tool dispatch, parallel agent scheduling or general multi-step AgentLoop is exposed. See [Android read-only Agent runtime v1](AGENT_READ_ONLY_ANDROID_RUNTIME.md).


## Project and task rules

- Project IDs and task IDs are UUID strings.
- Project names are unique. A duplicate project name update returns HTTP 409.
- Project status is limited to `active` or `archived`.
- Task status is limited to `open`, `in_progress`, `done` or `cancelled`.
- Task priority is limited to `low`, `normal`, `high` or `urgent`.
- An empty PATCH returns HTTP 422. Unknown IDs return HTTP 404.
- Task and file deletion require explicit confirmation.
- Project rename preserves existing conversation scope by updating matching `Conversation.project_name` values in the same SQLite transaction.
- The pinned Core Task model does not have due date, dependency, assignment or recurrence fields. These are not accepted by the Android API.

## Provider configuration

Provider secrets do not travel through ordinary FastAPI JSON routes. Flutter stores keys in Android secure storage and supplies them to the Python process through a private Kotlin MethodChannel. Python retains keys in memory only. Provider responses, diagnostics and audit payloads must never include keys.

Custom providers implement OpenAI-compatible `GET /models` and `POST /chat/completions`. The custom base URL must use HTTPS, and every DNS answer must be globally routable. Merged PR [#22](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/22) pins the selected IP for discovery and chat while preserving the configured hostname for the HTTP `Host` header and TLS SNI; redirects are disabled and HTTPX environment proxies are bypassed with `trust_env=False`. This transport hardening is in `main` and covered by `test_provider_dns_pinning.py` (merge CI [#50240995098](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50240995098)).

Cloud fallback is opt-in. A provider authentication error, rate limit, quota failure or network error must not silently trigger a second billable provider.

## Native full application backup

Backup and restore are native MethodChannel operations, not public FastAPI endpoints:
- `exportDatabaseBackup`
- `restoreDatabaseBackup`

The encrypted bundle contains the SQLite database and the content of every local file in the app-private file repository. Python validates the ZIP manifest, database migration revision and integrity, local file set, sizes and SHA-256 hashes before replacing data. Kotlin encrypts the complete bundle using AES-256-GCM and PBKDF2-HMAC-SHA256. Provider keys and process Bearer tokens are excluded. See [Database backup and restore](DATABASE_BACKUP_AND_RESTORE.md).

## Explicitly not provided by the embedded Android API

There are no routes for actual AgentLoop execution, MCP server/tools/resources/prompts, device administration, Notifications, Python/Next.js server updates or cross-device synchronization. Agent plans and approval decisions are stored but no tool is executed. Keep MCP, external write actions, device administration and notifications hidden until their services, schemas, authorization, persistence, confirmation policy and integration tests are implemented.

## Transport and lifecycle boundary

FastAPI binds to `127.0.0.1:8765` and runs while the app is in use. It is not a 24/7 service. Android can kill the process. The app-private SQLite database and local file blobs survive ordinary process restarts but are removed by uninstall/clear-data unless separately backed up.

Remote access needs a separately designed HTTPS and device-authentication architecture. Never relax loopback enforcement to make the app connect over LAN.


## Cursor pagination rollout state — PR #54 merged (2026-12-19)

- Project and task cursor pages are in main as part of merge commit `10bbcea2d4edd819c0bdedf789bb126281ec619c`.
- Feature candidate CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) passed all Python/FastAPI/SQLite/Flutter/Kotlin/Android ARM64 gates.
- Post-merge main CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) passed both jobs. Physical-device pagination, refresh and filter acceptance remain outstanding.
- Physical-device pagination, refresh, filter and offline-recovery acceptance remain required before production release.
