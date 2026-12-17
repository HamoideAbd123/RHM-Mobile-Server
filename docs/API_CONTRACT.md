# Embedded Android API contract

**Base URL:** `http://127.0.0.1:8765`  
**Listener:** loopback only. Do not expose this API on Wi-Fi/LAN or the public Internet.  
**Authentication:** every application route requires the runtime Bearer token except the minimal `GET /health` liveness route. Loopback peer and Host checks still apply to `/health`.

## Current main routes

| Capability | Method and path | Notes |
|---|---|---|
| Liveness | `GET /health` | Minimal status; still loopback-only. |
| Runtime readiness | `GET /mobile/health` | Authenticated; used by the Flutter client. |
| Runtime diagnostics | `GET /api/v1/runtime` | Versions and active SQLite migration revision. |
| Storage health | `GET /api/v1/storage/health` | Authenticated read-only SQLite health check. |
| Projects | `GET/POST /projects`, `GET/POST /api/v1/projects` | Core project list/create. |
| Project context | `GET /projects/{name}/context` | Proposed in [PR #21](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/21); unavailable on current main until merged. |
| Tasks | `GET/POST /tasks`, `GET/POST /api/v1/tasks` | Core task list/create. |
| Task updates | `PATCH /tasks/{id}` | Proposed in PR #21 with validation, SQLite persistence and audit event; unavailable on current main until merged. |
| Memories | `GET/POST /memories`, `GET /memories/search`, `GET/PATCH/DELETE /memories/{id}` | Pinned Core Memory service; deletion requires explicit confirmation. |
| Conversations | `GET/POST /conversations`, `PATCH/DELETE /conversations/{id}` | Delete requires explicit confirmation. |
| Message history | `GET /conversations/{id}/messages` | Cursor-paginated history. |
| Chat | `POST /conversations/{id}/messages`, `POST /conversations/{id}/messages/stream` | Core ChatService, request idempotency, project scope, SSE and persisted completion. |
| Provider discovery | `GET /providers` | Built-in and validated dynamic custom OpenAI-compatible providers. |

The service exposes versioned `/api/v1` aliases for the core routes where implemented. Request bounds, schemas and authorization are enforced by FastAPI/Pydantic and Core. Keep Flutter DTOs and tests aligned with the running backend rather than assuming that a legacy full-server method exists locally.

## Not part of the embedded Android API

The embedded server does not currently expose Agent execution, Audit browsing, registered Device administration, Notifications, MCP registry/tool management, or Python/Next.js `/server-update/*` operations. Those are full-server capabilities and must remain hidden in embedded Android mode until their required Core services, SQLite-compatible persistence, access controls, client contracts and tests are intentionally ported.

## Cloud credentials and provider routing

Android is cloud-provider-only; local Ollama/model inference is excluded. Provider credentials are stored through Android secure storage and transferred to the Python process over a private Kotlin MethodChannel. They are not stored in SQLite, ordinary preferences, diagnostics, logs or API responses. Cloud fallback is opt-in; a provider failure or quota/rate limit must not silently trigger another billable provider.

Custom provider URLs undergo validation and DNS checks, but transport-level resolved-IP pinning is a remaining DNS-rebinding security requirement.

## Android APK updates

The APK updater is outside the authenticated local API. It queries the fixed public GitHub Releases endpoint, validates the stable release metadata and expected APK/checksum assets, downloads over HTTPS, verifies SHA-256, then delegates installation to Android. It never sends the local RHM Bearer token to GitHub and does not require FastAPI to be running.

A normal third-party Android app cannot silently replace itself; the user confirms installation in Android's package installer. The repository currently has no published stable release with the expected assets.

## Transport boundary

HTTP is permitted only for same-device loopback traffic. Never change the listener to `0.0.0.0` or allow LAN access as a shortcut. Remote access requires a separately designed HTTPS, device-identity, authorization and replay-protection architecture plus security review.
