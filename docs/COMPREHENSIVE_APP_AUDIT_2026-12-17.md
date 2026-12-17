# RHM Android — comprehensive application audit (2026-12-17)

## Scope and method

This audit compares the current `main` baseline (`a106e00214637679513cb92e20108f78d2d82e39`) across the Flutter navigation and screens, `RhmApiClient`, the embedded FastAPI routes, the SQLite/Core adapter, migrations, provider setup, update flow, CI workflows, and the existing acceptance documentation.

The audit branch is intentionally separate from `main`. It does not modify the upstream `rhm-personal-ai-core` repository or publish an APK.

## Findings

### Fixed in this proposed branch

| Severity | Finding | Change |
|---|---|---|
| High | The Projects screen opens a detail page that requests `GET /projects/{name}/context`, but the embedded FastAPI server did not implement that route. The page therefore failed after a project was opened. | Added authenticated versioned and unversioned routes backed by the existing Core `compile_project_context` service. |
| High | The Tasks screen exposes status changes and the API client sends `PATCH /tasks/{id}`, but the embedded FastAPI server had no matching route. | Added a strict Pydantic patch contract and an SQLite adapter that validates the change, persists it, and writes a `task.updated` Core audit event. |
| Medium | The published API contract described old full-server endpoints and port 8000 as if they belonged to the embedded app. The embedded Android listener is on port 8765. | Rewrote the API contract around the actual loopback runtime and explicitly separated full-server-only features. |
| Medium | Repository status and architecture documents still identified PR #16 as the active unmerged implementation, although newer work had landed in `main`. | Refreshed README, architecture, status and integration documentation; added this audit report. |

New Python integration tests cover project context aggregation, authentication, unknown projects, task status/priority changes, audit recording, invalid/empty updates, and missing tasks.

### Confirmed limitations — not silently represented as complete

| Area | Verified state | Required follow-up |
|---|---|---|
| Agent, Audit, Devices, Notifications, MCP and server-side updates | These routes are absent from the embedded FastAPI slice. The Android module-availability gate excludes them in embedded mode. | Port each only with its Core service, schema/migrations, access controls, UI contract and integration tests. Keep hidden until then. |
| Custom provider management | Current `main` has only built-in providers. Draft PR #17 now adds custom onboarding plus rename, API-key rotation after successful validation, and removal while retaining conversation history. | These proposed changes remain unmerged and require latest CI and physical-device acceptance. Other protocols still need dedicated adapters. |
| Custom provider URL safety | PR #17 now checks DNS answers at discovery/provider construction and rejects non-global answers; saving configuration remains offline-safe and redirects are disabled. Resolved IPs are not pinned into the HTTP transport, so DNS-rebinding time-of-check/time-of-use remains possible. | Add transport-level IP pinning or complete a documented security review before production rollout. |
| Automatic app update settings | Draft PR #19 adds a dedicated settings/diagnostics screen and passed CI run 50146656434, including Flutter, Kotlin and debug ARM64 build steps. It is not merged into `main`. | Merge only after review, publish a signed stable GitHub Release, then test download, SHA-256 rejection, Android installer approval, update-in-place and data preservation on a physical phone. |
| Production release availability | The release workflow is merged, but a workflow definition alone does not prove that a stable release and assets are published. | Verify the release tag, APK and checksum asset before expecting the in-app updater to find an update. |
| Physical-device behavior | CI is host-side and builds a debug artifact. No physical-device acceptance is demonstrated by the inspected CI runs. | Test on the target Huawei/Android 10 phone and any newer supported Android versions. |
| SQLite backups | The active Android store uses app-private SQLite. This audit did not find a user-facing backup/restore acceptance path. | Design encrypted export/import or a tested backup strategy before describing the local database as recoverable after uninstall or clear-data. |
| Cloud chat | Embedded Android uses cloud providers only; it is not an offline local-model assistant. | Test a real provider with a user-owned key, quota/rate-limit behavior, cancellation and reconnect. Never put keys into source or CI. |

## Current feature map

### Embedded modules available in Android mode

- Chat and persistent conversations, with history pagination and Core ChatService requests.
- Projects and tasks, including the two missing route repairs proposed in this branch.
- Memory CRUD/search through the pinned Core Memory service.
- Voice diagnostics and device-local audio library.
- Local runtime controls and general settings.
- App update checks/downloading are available in the current branch proposal PR #19; they are not part of the current `main` Settings UI.

### Full-server modules intentionally unavailable in embedded Android mode

Agent execution, audit-event browsing, registered-device administration, Notifications, MCP integrations, and Python/Next.js server-update management. Their legacy Flutter screens and API methods must not be mistaken for embedded support. The navigation guard is the intended protection against opening those modules in the standalone Android runtime.

## Architecture and security invariants rechecked

- FastAPI binds to `127.0.0.1:8765`; it is not a LAN server.
- The minimal `/health` liveness route still passes through the loopback middleware. Application routes require the process-local Bearer token.
- SQLite stays inside Android app-private storage. Foreign keys, busy timeout and WAL are configured on the SQLAlchemy connection.
- Memory and Chat behavior continues to use the pinned Core slice. The Core repository itself is untouched.
- SQLite does not implement PostgreSQL row-level `SELECT FOR UPDATE`; Chat uses the app adapter's per-conversation serialization. The new task update is a short SQLite transaction and does not hold a database lock while calling a provider.
- Built-in provider keys are transferred through the Android secure-storage / private MethodChannel boundary. They must never be stored in SQLite or logs.
- Debug and production package IDs differ. Do not install debug builds as production updates or change the production signing identity.
- Android's ordinary package installer requires user confirmation; the app updater cannot promise silent installation.

## CI and release evidence at audit time

- PR #17: Earlier [CI run 50099414022](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50099414022) failed Flutter static analysis; that lint was fixed, and custom provider DNS checks, cache and lifecycle management were added. Latest run [50151252036](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50151252036) is still in progress; final Flutter/Kotlin/APK results are not yet known.
- PR #19: [CI run 50146656434](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50146656434) passed Flutter tests/analysis, Kotlin runtime unit tests, Android ARM64 debug build, package identity and related CI assertions.
- PR #20: Earlier [CI run 50150284456](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50150284456) passed the Python integration step but remained in ARM64 wheel preparation. After adding a test for clearing an optional task description, latest run [50151404855](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50151404855) is pending; final CI is not yet known.
- None of these CI results substitutes for a signed production release or physical-device acceptance.

## Acceptance checklist before calling the app stable

- [ ] All PRs reviewed and intentionally merged; no direct unreviewed changes to `main`.
- [ ] Flutter tests, static analysis, Python integration tests, Kotlin tests and Android ARM64 debug build pass on the exact merged commit.
- [ ] Project creation/detail/context, task create/list/status update, Memory CRUD/search, conversation CRUD/history and streamed chat all pass on a real phone.
- [ ] Cold-start, server stop/start, app process death and restart preserve SQLite data and restore a healthy connection.
- [ ] Real Gemini/DeepSeek/OpenAI credentials are tested without exposing them; invalid key, quota, network loss, cancellation and reconnect have safe outcomes.
- [ ] App update stable release discovery, asset validation, checksum rejection and explicit installer flow work.
- [ ] Signed production update installs over the previous production build without losing app-private data.
- [ ] No unsupported Agent/Audit/Devices/Notifications/MCP/server-update entry is exposed in embedded Android mode.
- [ ] Backup/restore behavior and data-loss expectations are documented and tested.
- [ ] No API key, bearer token, private key or signing secret appears in repository files, logs, screenshots or issue comments.

## Conclusion

The audit found two direct user-visible API gaps in otherwise displayed workspace features and repairs them in this branch. It also confirms that several advanced full-server modules are intentionally excluded from the embedded Android build, that PR #17 has fixed the previously failing lint, adds provider lifecycle controls and DNS checks, but still has a DNS-rebinding transport limitation and pending CI, and that PR #19 is CI-green but not merged or device-accepted. The application should not be described as fully complete or production-accepted until the remaining checklist passes.
