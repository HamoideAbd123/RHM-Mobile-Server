# RHM Mobile — Notion specification implementation matrix

**Review date:** 2026-12-18  
**Source of truth for the Android deployment:** Notion page *RHM — Standalone Runtime & AI Provider Gateway Execution Plan (2026-12-15)*.  
**Product requirements:** Notion *RHM — Master Product & Engineering Specification + Multi-Agent Projects* and *UI/UX Engineering Specification*.  
**Android repository:** `HamoideAbd123/RHM-Mobile-Server`  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

## Which Notion decisions apply

The December 15 standalone-runtime decision supersedes older Android Personal Server / Termux plans and the earlier laptop/PostgreSQL continuity design for the first standalone Android product:

- Flutter is the Android UI.
- Kotlin owns Android lifecycle and hosts CPython using Chaquopy.
- FastAPI/Uvicorn listens only on `127.0.0.1:8765`.
- SQLite is stored in app-private Android storage.
- Cloud AI inference only; local Ollama/local inference is not part of the Android runtime.
- No Termux, PRoot, Debian userland, PostgreSQL daemon, boot receiver or guaranteed 24/7 server.
- Local projects, tasks, memory, history and files should remain usable without internet; cloud inference requires an internet connection.
- Multi-device sync is explicitly optional/future, not a prerequisite for the standalone Android MVP.

Older Notion pages about laptop-first Postgres, Tailscale, Android boot-started Termux, or always-on server management are preserved as historical context and are not implementation instructions for this Android baseline.

## Requirement-to-code matrix

Status terminology:
- **Merged baseline:** present in `main`.
- **Proposed in this branch:** implemented in this branch but not merged or release-tested.
- **Partial:** visible or implemented in part; remaining behavior is listed.
- **Deferred by decision:** not part of this Android standalone MVP.
- **Not implemented:** not yet delivered in the embedded Android runtime.

| Notion requirement | Current evidence / code area | Status | Remaining acceptance |
|---|---|---|---|
| Embedded runtime, loopback auth, SQLite | Chaquopy host, embedded FastAPI, SQLAlchemy SQLite adapter, main migrations through 0005; PR #22 adds revisions 0006–0007 | Merged baseline / branch extension | Physical-device cold start/stop, database and blob persistence after process death and upgrade |
| Projects list/create/context | Core project service, Flutter project detail page and context compiler route | Main baseline; context/API parity merged by PR #21 | Verify context rendering and isolation on phone |
| Project rename/archive/restore | Project PATCH adapter, strict validation, audit event, Flutter detail actions | Proposed in PR #22 | Test duplicate names, historical conversations and archived project behavior on phone |
| Tasks list/create/status/update | Core task service and audited Task PATCH in the Android API | Merged by PR #21 | Verify task status, priority, description clearing and audit events on phone |
| Task delete | Task DELETE adapter, explicit confirmation, audit events and Flutter action | Proposed in PR #22 | Verify the confirmation gate and deletion behavior on phone |
| Memory CRUD/search | Pinned Core Memory service and authenticated embedded routes | Merged baseline | Acceptance for provenance display, memory editing/deletion and cross-project isolation |
| Conversations/history/chat/SSE | Core ChatService, cursor history, idempotency keys, project scope, SSE stream | Merged baseline | Physical network interruption, cancellation, retry and real provider behavior |
| Built-in and custom cloud providers | Secure-storage boundary, dynamic registry, OpenAI-compatible custom providers; PR #22 adds pinned-IP transport and proxy bypass | PR #17 merged to main; hardening proposed in PR #22 | Test live credentials, quotas and pinned transport on a real phone |
| App automatic APK update | Stable GitHub Release discovery, checksum, Android installer, Settings diagnostics | PR #18 and PR #19 merged to main | A stable tagged release and signed APK must exist; verify update-in-place and data preservation on device |
| Full encrypted app backup/restore | Consistent SQLite snapshot + every local file blob + manifest, AES-256-GCM/PBKDF2, SHA-256/ZIP/schema checks, MediaStore Download, rollback of DB and file tree | Proposed in this branch | CI and device acceptance on two Android installations, wrong password, tampering, process death, low-memory and 256 MiB boundary |
| Voice / speech | TTS, speech-to-text plugin, voice diagnostics and local audio library | Partial | Full audio streaming, cancellation, VAD, reconnect/recovery and Arabic/Sudanese quality evaluation |
| Activity / audit feed | Authenticated filtered/paginated local API, payload redaction, Arabic activity UI and tests | Proposed in this branch | Verify event coverage, pagination, filters and safe redaction on phone |
| Agent control plane and multi-agent plans | Pinned Core contracts + SQLite agent profiles, explicit project grants, planned runs, approval records, bounded DAG validation, UI and tests; execution is disabled | Partial / proposed in this branch | Add crash recovery and concurrency admission, revalidate grants at execution time, integrate AgentLoop only after approval enforcement; no tools execute yet |
| MCP tools/resources/prompts | Core has gateway contracts, but no embedded Android MCP transport, registry, tool invocation or persistence | Not implemented | Port only through Core Tool Gateway with allowlists, read-only defaults, approvals, OAuth/credential isolation and audited invocation |
| Local files/artifacts | SQLite metadata + app-private opaque blob store, 10 MiB allowlisted uploads, MIME/signature checks, hash-verified download, explicit delete, text/image/PDF previews and tests | Proposed in this branch | Device acceptance for document picker, Arabic filenames, PDF viewer, storage exhaustion and restore with full backup |
| Notifications/device admin/server-side updates | Full-server UI/API methods exist but embedded server schema/routes are intentionally excluded | Deferred/Not implemented | Port with native Android permission/lifecycle rules only if the standalone product scope explicitly requires them |
| Multi-device sync / laptop continuity | Older docs propose this; Dec 15 standalone decision says optional/future | Deferred by decision | Do not add sync, Postgres or Tailscale to the Android standalone MVP |

## UI/UX implementation rules applied

All controls added in this branch must:
- Have a real action, disabled/loading state, and success/error result.
- Preserve RTL Arabic and LTR technical values, including file paths and provider identifiers.
- Confirm irreversible actions such as task deletion and database restore.
- Keep secrets masked and out of logs, ordinary preferences, SQLite and API responses.
- Show only capabilities actually implemented by the embedded service.
- Keep unsupported Agent, Audit, Devices, Notifications and MCP destinations hidden in embedded Android mode.

## Data and security invariants

- Project and task mutations run through the Android SQLite adapter and write Core audit events.
- Project rename updates existing conversation project scopes in the same transaction so older chats do not point to a non-existent project name.
- The local API remains loopback-only and authenticated; no LAN listener is introduced.
- Provider credentials remain in Android secure storage and Python process memory only.
- Full encrypted backups include SQLite and app-private file blobs, but exclude provider credentials and process bearer tokens. The backup passphrase is not persisted by the app.
- A restore is accepted only after GCM authentication, SQLite integrity check, required-table verification and the supported Alembic revision check.
- The previous local database is retained as an app-private recovery copy after a successful restore.
- No changes are made to the separate Core source repository.

## Current release and validation boundary

- The Android release workflow is merged, but it only publishes when a stable version tag is pushed.
- PR #17 (dynamic providers), PR #19 (update settings/diagnostics) and PR #21 (project context / task PATCH parity) are merged into `main` as of 2026-12-18.
- PR #22 remains open. Its branch includes project rename/archive, task deletion, Activity, local Files, Agent planning/approval, full encrypted backup/restore and custom-provider transport hardening; none of those branch-only additions is in a published APK.
- CI is asynchronous and must be checked against the latest branch SHA. A completed Python step alone is not proof that Flutter, Kotlin and ARM64 packaging passed.
- No claim of full production acceptance is valid until CI passes on the merged SHA and the user tests the signed app on a real phone.

## Next implementation wave after this branch

1. Complete CI for the full branch, including Python, Flutter analyze/tests, Kotlin crypto and ARM64 packaging.
2. Validate full backup/restore (SQLite + local files) on the target phone and a clean second installation.
3. Complete Agent concurrency admission and crash recovery; keep tool execution disabled until runtime authorization is rechecked for each operation.
4. Add MCP only through the pinned Core Tool Gateway after approval and credential-isolation tests pass.
5. Complete voice cancellation/reconnect and Arabic/Sudanese evaluation.
6. Reassess optional cross-device synchronization only as a separate product decision.
