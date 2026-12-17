# Android local FastAPI and Core integration

**Architecture:** standalone Flutter Android app with Kotlin/Chaquopy, FastAPI/Uvicorn and app-private SQLite.  
**Embedded listener:** `127.0.0.1:8765`.  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`.  
**Expanded Notion implementation:** `feature/notion-spec-completion-2026-12-17` (not merged).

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
- Required Core migrations plus Android-specific SQLite graph joins through `0005_conversation_project_scope`.

The normal Core `rhm/api/main.py` and `rhm/db/session.py` are deliberately not imported. No global PostgreSQL engine is created. The original Core repository is not modified.

## API surface

The actual embedded contract is maintained in [API_CONTRACT.md](API_CONTRACT.md). Main routes include:

| Domain | Operations |
|---|---|
| Runtime | `GET /health`, authenticated `/mobile/health`, `/api/v1/runtime`, `/api/v1/storage/health` |
| Projects | List/create in main; context, rename and archive/restore in the proposed Notion branch |
| Tasks | List/create in main; update and confirmed delete in the proposed Notion branch |
| Memory | Core create/list/search/get/update/delete |
| Conversations | Create/list/rename/confirmed delete, cursor-paginated history |
| Chat | Core ChatService, request idempotency, project scope, SSE deltas and persisted completion |
| Providers | Built-in Gemini/DeepSeek/OpenAI and custom OpenAI-compatible provider registry |

### Notion branch: project/task lifecycle

The proposed branch adds:
- `GET /projects/{name}/context` using the existing Core context compiler.
- `PATCH /projects/{id}` for unique-name update, description set/clear and `active/archived` state.
- On project rename, matching existing conversation `project_name` scopes are updated in the same transaction.
- `PATCH /tasks/{id}` for title/description/status/priority, including explicit null to clear a description.
- `DELETE /tasks/{id}` with an explicit `confirm: true` request.
- Audit records for project/task updates and task deletion.

The Core Task schema currently has no due date, dependencies, assignee or recurrence fields. These need a deliberate schema/Core extension and migration before being exposed.

## Provider credential boundary

Built-in and custom provider keys are stored with Android secure storage. Kotlin passes selected credentials over a private MethodChannel when the embedded Python process starts. Python holds them in memory, not SQLite or API responses. The custom provider protocol currently supports the OpenAI-compatible model catalog and chat-completions endpoints.

The registry rejects unsafe URL forms, disables redirects and checks that DNS answers are globally routable. The HTTP transport does not pin the resolved IP yet, so DNS rebinding remains a hardening task before production acceptance of arbitrary custom endpoints.

## Encrypted SQLite backup/restore — proposed branch

The Notion branch adds a native backup screen and a private MethodChannel:
- Python uses SQLite's online backup API to create a consistent, integrity-checked snapshot.
- Kotlin encrypts it as `.rhmbak` using AES-256-GCM with a PBKDF2-HMAC-SHA256 derived key.
- Android 10+ writes to `Downloads/RHM` using MediaStore; older versions use app-specific Documents.
- Restore accepts a user-selected file materialized in app cache, authenticates it before replacement and validates SQLite integrity, required tables and schema revision.
- A private recovery copy of the previous database is preserved before replacement.
- API keys and Bearer tokens are excluded because they are not stored in SQLite.

See [DATABASE_BACKUP_AND_RESTORE.md](DATABASE_BACKUP_AND_RESTORE.md). Device validation is still required.

## Security boundaries

- The server binds to `127.0.0.1`, rejects non-loopback clients and Host values.
- Application endpoints require a constant-time Bearer token comparison.
- Provider keys are not logged, returned in JSON or written to SQLite.
- The client disables redirects for local HTTP calls.
- SQLAlchemy uses SQLite foreign keys, WAL, busy timeout and explicit scoped sessions.
- Chat work is serialized per conversation; separate conversations remain independently runnable.
- Side-effecting operations are not silently exposed as tools. Any future Agent/MCP integration must use Core Tool Gateway policy, explicit approvals and audit records.

## Excluded from the embedded service

Agent runtime and durable runs/approvals, Activity/Audit browsing, device administration, Notifications, MCP registry/tools/resources/prompts, local file repository and Python/Next.js server-update operations are not integrated into this embedded slice. The More/navigation availability gate hides unsupported destinations in Android mode.

Do not port these by copying full-server routers or database sessions. Add Android-compatible persistence, ownership, authorization, strict validation, explicit side-effect approval, safe error mapping and integration tests first.

## CI and device acceptance

Host CI runs Python tests against disposable SQLite databases, Flutter unit/widget tests, Flutter static analysis, Kotlin tests and ARM64 debug packaging. CI does not prove:
- Chaquopy startup on a physical phone.
- SQLite persistence across process death and app upgrade.
- Live provider authentication, quota and network behavior.
- Android MediaStore and document-picker compatibility.
- Backup restore under process death or low storage.
- Signed update installation over a previous production build.

Complete [NOTION_SPEC_IMPLEMENTATION_2026-12-17.md](NOTION_SPEC_IMPLEMENTATION_2026-12-17.md) before declaring the standalone app production-accepted.
