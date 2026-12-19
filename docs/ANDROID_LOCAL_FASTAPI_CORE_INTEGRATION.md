# Android local FastAPI and Core integration

**Architecture:** standalone Flutter Android app with Kotlin/Chaquopy, FastAPI/Uvicorn and app-private SQLite.  
**Embedded listener:** `127.0.0.1:8765`.  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`.  
**API parity:** PR [#21](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/21) merged into `main` on 2026-12-18.  
**Expanded Notion implementation:** `feature/notion-spec-completion-2026-12-17` / PR [#22](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/22) (open; not merged or released).

## Purpose and accepted deployment

The Android app contains the UI and application server. It does not require a Termux or PRoot userland, a PostgreSQL process, a laptop, a Tailscale connection or a boot-started service.

- Flutter owns user interaction and makes authenticated loopback HTTP/SSE requests.
- Kotlin starts and stops CPython through Chaquopy, creates a process-local Bearer token and owns the private MethodChannel.
- FastAPI exposes only supported Android Core operations and listens on loopback.
- The Android adapter owns the SQLite engine, migrations and scoped SQLAlchemy sessions.
- AI inference uses cloud providers. Local Ollama inference is excluded from the Android slice.

The server starts while the app is being used. Android can terminate the process; the architecture does not promise a 24/7 service.

## Included pinned Core slice

The Android repository vendors a narrow source subset from the pin above:
- `rhm/core/projects.py`, `tasks.py`, `memory.py`, `context.py`, `chat.py`, `audit.py`, `providers.py`, `provider_registry.py`, `router.py`.
- Project, Task, Memory, Conversation, ConversationMessage and audit Event models.
- Agent domain contracts for profile, run lifecycle, project authorization, approval records and multi-agent task DAGs.
- Required Core migrations plus Android SQLite graph joins through `0005_conversation_project_scope`, then proposed Android migrations `0006_android_agent_foundation` and `0007_android_local_files`.

The normal Core `rhm/api/main.py` and `rhm/db/session.py` are deliberately not imported. No global PostgreSQL engine is created. The original Core repository is not modified.

## API surface

The full embedded contract is maintained in [API_CONTRACT.md](API_CONTRACT.md). Main route groups include:

| Domain | Operations | State |
|---|---|---|
| Runtime | `GET /health`, authenticated `/mobile/health`, `/api/v1/runtime`, `/api/v1/storage/health` | Baseline |
| Projects | List/create; context, rename and archive/restore | Context and lifecycle proposed |
| Tasks | List/create; update and confirmed delete | Edit/delete proposed |
| Memory | Core create/list/search/get/update/delete | Baseline |
| Conversations | Create/list/rename/confirmed delete, cursor-paginated history | Baseline |
| Chat | Core ChatService, request idempotency, project scope, SSE deltas and persisted completion | Baseline |
| Providers | Built-in Gemini/DeepSeek/OpenAI and custom OpenAI-compatible provider registry | PR #17 merged |
| Activity | Authenticated filtered/paginated local audit feed with redacted payloads | Proposed |
| Files | Owner-scoped metadata, blob upload/download/delete and previews | Proposed |
| Agent control plane | Profiles, explicit project grants, planned runs, approval records and DAG plans | Proposed; execution disabled |

### Project and task lifecycle

The proposed branch adds:
- `GET /projects/{name}/context` using the existing Core context compiler.
- `PATCH /projects/{id}` for unique-name update, description set/clear and `active/archived` state.
- On project rename, matching existing conversation `project_name` scopes are updated in the same transaction.
- `PATCH /tasks/{id}` for title/description/status/priority, including explicit null to clear a description.
- `DELETE /tasks/{id}` with an explicit `confirm: true` request.
- Audit records for project/task updates and task deletion.

The Core Task schema currently has no due date, dependencies, assignee or recurrence fields. These need a deliberate schema/Core extension and migration before being exposed.

### Activity feed

The proposed `GET /activity` API supports bounded pagination and filters by event/entity type. Its response includes only safe event metadata and whitelisted changed-field names; raw payload text, arbitrary descriptions and secrets are not returned. Flutter renders the activity timeline. It is not a complete system-wide Agent/MCP activity log because execution engines are not integrated.

### Local file repository

The proposed branch stores local file blobs under generated opaque storage keys in an app-private `rhm_files` directory. SQLite stores project association, original filename metadata, MIME type, size and SHA-256. Uploads allow only PDF, UTF-8 text/Markdown/CSV/JSON, PNG, JPEG and WebP, with a 10 MiB per-file bound, extension/signature validation and path-traversal rejection. Downloads recheck SHA-256; deletes require explicit confirmation. Flutter supports text/image previews and launches the Android document viewer for PDF.

HTML, SVG, scripts and executable formats are rejected. Device testing is still required for document picker compatibility, Arabic filenames and storage exhaustion.

### Agent control plane — no execution

The proposed branch persists Agent profiles, explicit owner/project grants, planned runs, approval requests/decisions and multi-agent DAG task plans using pinned Core contracts. The Flutter UI can create profiles, grant read-only project scope, save a DAG, request a review record, and accept/reject that record.

There is no AgentLoop, background scheduler, Core Tool Gateway invocation, MCP tool execution, external network action or file mutation. `approved` records a review decision only; it is not an execution permit. Execution remains disabled until invocation-time owner/project/grant checks, concurrency admission, crash recovery and audited result handling are integrated.

## Provider credential boundary

Built-in and custom provider keys are stored with Android secure storage. Kotlin passes selected credentials over a private MethodChannel when the embedded Python process starts. Python holds them in memory, not SQLite or API responses. The custom provider protocol currently supports the OpenAI-compatible model catalog and chat-completions endpoints.

The registry rejects unsafe URL forms and requires every DNS answer to be globally routable. Merged PR [#22](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/22) pins discovery, non-streaming chat and streaming chat to a selected validated IP, preserves the configured hostname for the HTTP `Host` header and TLS SNI, disables redirects and sets HTTPX `trust_env=False` so environment proxies cannot bypass the pinned destination. Its merge-head CI [#50240995098](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50240995098) passed. Regression coverage is retained in `test_provider_dns_pinning.py`; this is not a general outbound policy for future MCP transports.

## Full encrypted application backup/restore — proposed branch

The full backup bundles a consistent SQLite snapshot and every file blob registered by the app-private file repository. A manifest binds the schema revision, DB SHA-256, file count, opaque keys, byte sizes and per-file SHA-256 values. Python verifies the complete bundle and file set before restore. Kotlin encrypts the entire bundle using AES-256-GCM with a PBKDF2-HMAC-SHA256 key and exports to Android Downloads.

Restore accepts only a user-selected file materialized in app cache. It stops the embedded server, validates the ZIP/container, database integrity, required table set, migration revision, file metadata and file hashes, then swaps the database/file directory. Previous DB and file data are retained privately for recovery. Provider keys and process Bearer tokens are excluded.

See [DATABASE_BACKUP_AND_RESTORE.md](DATABASE_BACKUP_AND_RESTORE.md). Device validation is still required.

## Security boundaries

- The server binds to `127.0.0.1`, rejects non-loopback clients and Host values.
- Application endpoints require a constant-time Bearer token comparison.
- Provider keys are not logged, returned in JSON or written to SQLite.
- The client disables redirects for local HTTP calls.
- SQLAlchemy uses SQLite foreign keys, WAL, busy timeout and explicit scoped sessions.
- Chat work is serialized per conversation; separate conversations remain independently runnable.
- Agent and MCP side effects remain disabled until the Core Tool Gateway and runtime approval/revalidation policy are integrated and tested.

## Excluded from the embedded service

There are no routes for actual AgentLoop execution, MCP transport/tools/resources/prompts, registered-device administration, Notifications, Python/Next.js server-update operations or cross-device sync. Do not enable these destinations by copying full-server routers or sessions. Add Android-compatible persistence, ownership, authorization, safe validation, explicit approval, redacted audit and integration tests first.

## CI and device acceptance

Host CI runs Python tests against disposable SQLite databases, Flutter unit/widget tests, Flutter static analysis, Kotlin tests and ARM64 debug packaging. CI does not prove:
- Chaquopy startup on a physical phone.
- SQLite and file-blob persistence across process death and app upgrade.
- Live provider authentication, quota and network behavior.
- Android MediaStore and document-picker compatibility.
- Full backup/restore under process death, wrong passphrase, altered files or low storage.
- Signed update installation over a previous production build.

Complete [NOTION_SPEC_IMPLEMENTATION_2026-12-17.md](NOTION_SPEC_IMPLEMENTATION_2026-12-17.md) before declaring the standalone app production-accepted.
