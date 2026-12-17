# Embedded Android API contract

**Runtime base URL:** `http://127.0.0.1:8765`  
**Listener:** loopback only; never exposed on Wi-Fi/LAN or a public interface.  
**Authentication:** every application API endpoint requires the per-process Bearer token supplied by the Kotlin host, except the deliberately minimal `GET /health` liveness endpoint. The HTTP middleware still rejects non-loopback peers and Host values.

## Implemented by the embedded Android FastAPI service

| Capability | Method and path | Notes |
|---|---|---|
| Liveness | `GET /health` | Minimal status only; loopback middleware still applies. |
| Authenticated readiness | `GET /mobile/health` | Used by the Flutter client. |
| Runtime diagnostics | `GET /api/v1/runtime` | Reports runtime versions and active SQLite migration revision. |
| Storage health | `GET /api/v1/storage/health` | Read-only SQLite check. |
| Projects | `GET/POST /projects` | Core project list and create operations. |
| Project context | `GET /projects/{name}/context` | Core context compiler; includes open tasks and non-expired project memories. Added by the API-parity audit branch; it is not available in the current `main` release until that branch is merged. |
| Tasks | `GET/POST /tasks` | Core task list and create operations. |
| Task updates | `PATCH /tasks/{id}` | Validated status/priority/title/description update and audit event. Added by the API-parity audit branch; it is not available in the current `main` release until that branch is merged. |
| Memories | `GET/POST /memories`, `GET /memories/search`, `GET/PATCH/DELETE /memories/{id}` | Uses the pinned Core Memory service; deletion requires explicit confirmation. |
| Conversations | `GET/POST /conversations`, `PATCH/DELETE /conversations/{id}` | Delete requires explicit confirmation. |
| Message history | `GET /conversations/{id}/messages` | Cursor-paginated history. |
| Chat | `POST /conversations/{id}/messages` and `POST /conversations/{id}/messages/stream` | Core ChatService, idempotency key, project scope, SSE deltas and persisted completion. |
| Provider discovery | `GET /providers` | Current `main` supports built-in Gemini, DeepSeek and OpenAI cloud providers. Dynamic custom onboarding is still in Draft PR #17. |

The service also provides versioned `/api/v1` aliases for the core routes where implemented. Exact request limits and validation are enforced by FastAPI/Pydantic and the Core service layer. Keep Flutter DTOs and endpoint tests aligned with these contracts.

## Not included in the embedded Android server

The following older/full-server client operations are **not** implemented by the embedded FastAPI slice: Agent execution, Audit listing, registered Device administration, Notifications, MCP server/tool management, and Python/Next.js `/server-update/*` operations. The Android navigation availability gate intentionally hides unsupported server modules in embedded-Android mode. Do not wire those legacy API methods into this local runtime until their required backend services, schema/migrations, authorization rules and acceptance tests are intentionally ported.

This restriction does not remove those capabilities from the separate full RHM server. It means only that they are not available from the standalone embedded Android backend today.

## Cloud provider configuration

The Android runtime is cloud-provider-only. It does not enable local Ollama discovery or local model inference. Provider credentials are stored through the Android secure-storage boundary and are transferred to the Python process through the private Kotlin MethodChannel. Never store credentials in SQLite, ordinary preferences, diagnostics, API responses, fixtures or CI logs.

Cloud fallback is opt-in and is sent as disabled by the current Flutter chat client. A provider authentication error, quota/rate limit or network failure must be presented as a safe error; it must not silently switch to another billable provider.

## Android app updates

The Android app updater is separate from the embedded API. It checks the fixed public GitHub Releases endpoint for `HamoideAbd123/RHM-Mobile-Server`, validates the release tag and exact APK/checksum assets, downloads the APK, verifies SHA-256, then delegates installation to Android. It does not send the local RHM Bearer token to GitHub and does not require FastAPI to be running.

The production release workflow is in `.github/workflows/mobile-release.yml`. A configured workflow is not proof that a release is currently published: verify the GitHub Releases page before expecting an update to appear. Android still requires user approval in the package installer for a normal sideloaded update.

## Transport and lifecycle boundary

The server binds to `127.0.0.1:8765` and runs while the application runtime is in use. It is not a guaranteed 24/7 service. The app-private SQLite database survives ordinary app process restarts but is removed by uninstall/clear-data unless the user has a separate backup. Remote access requires a separately designed HTTPS/device-authentication architecture and security review; do not relax loopback restrictions to make a phone connect over LAN.
