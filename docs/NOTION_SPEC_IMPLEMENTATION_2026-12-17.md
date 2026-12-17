# RHM Mobile — Notion specification implementation matrix

**Review date:** 2026-12-17  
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
| Embedded runtime, loopback auth, SQLite | Chaquopy host, embedded FastAPI, SQLAlchemy SQLite adapter, migration chain through 0005 | Merged baseline | Physical-device cold start/stop, database persistence after process death and upgrade |
| Projects list/create/detail/context | Core project service, Flutter project detail page, context compiler | Merged baseline plus context route in PR #20 and this branch | Verify the branch route is merged before expecting details/context in an installed release |
| Project rename/archive/restore | Project PATCH adapter, strict validation, audit event, Flutter detail actions | Proposed in this branch | Test duplicate names, historical conversations, archived project behavior on phone |
| Tasks list/create/status | Core task service and Flutter tasks screen | Merged baseline | Verify task status transitions on phone |
| Task edit/delete | Task PATCH/DELETE adapters, audit events, Flutter edit and confirmed delete actions | Proposed in this branch | Test null description clearing and explicit delete confirmation on phone |
| Memory CRUD/search | Pinned Core Memory service and authenticated embedded routes | Merged baseline | Acceptance for provenance display, memory editing/deletion and cross-project isolation |
| Conversations/history/chat/SSE | Core ChatService, cursor history, idempotency keys, project scope, SSE stream | Merged baseline | Physical network interruption, cancellation, retry and real provider behavior |
| Built-in and custom cloud providers | Secure-storage boundary, dynamic registry, OpenAI-compatible custom providers | PR #17 merged to main | Test live credentials and quotas on a real phone; complete DNS pinning before custom URL production use |
| App automatic APK update | Stable GitHub Release discovery, checksum, Android installer, Settings diagnostics | PR #18 and PR #19 merged to main | A stable tagged release and signed APK must exist; verify update-in-place and data preservation on device |
| Encrypted local database backup/restore | SQLite online backup, integrity/revision checks, AES-256-GCM, PBKDF2, MediaStore Download, private rollback snapshot | Proposed in this branch | CI and device acceptance for restore, wrong password, tampered data, process death, low-memory and large databases |
| Voice / speech | TTS, speech-to-text plugin, voice diagnostics and local audio library | Partial | Full audio streaming, cancellation, VAD, reconnect/recovery and Arabic/Sudanese quality evaluation |
| Activity / audit feed | Core audit events are written for selected mutations; no complete embedded audit API/UI | Partial | Implement filtered, paginated local activity API and UI before exposing Activity as a complete module |
| Agent profiles, durable runs, approvals | Core repository has agent contracts, registry, run/approval stores; embedded Android slice does not mount them | Not implemented | Port an SQLite-compatible durable run/approval adapter, bounded concurrency, recovery, owner scope and safe lifecycle transitions; do not execute write tools until approval enforcement works |
| MCP tools/resources/prompts | Full Core has MCP client/gateway; embedded Android API has no MCP routes or persistence | Not implemented | Port only through Core Tool Gateway with allowlists, read-only defaults, approvals, OAuth/credential isolation and audited invocation |
| Local files/artifacts | No complete embedded file repository, metadata table, secure upload/download and preview flow | Not implemented | Add app-private storage, strict file size/MIME/signature checks, hashed metadata, path isolation, upload/download/preview/delete and tests |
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
- Encrypted backups exclude provider credentials and process bearer tokens. The backup passphrase is not persisted by the app.
- A restore is accepted only after GCM authentication, SQLite integrity check, required-table verification and the supported Alembic revision check.
- The previous local database is retained as an app-private recovery copy after a successful restore.
- No changes are made to the separate Core source repository.

## Current release and validation boundary

- The Android release workflow is merged, but it only publishes when a stable version tag is pushed.
- PR #17 (dynamic providers) and PR #19 (update settings/diagnostics) are merged as of the review date.
- The earlier API-parity PR #20 remains open. The new comprehensive implementation branch includes the route fixes plus project/task lifecycle and backup work; it has not yet been merged.
- CI is asynchronous and must be checked against the latest branch SHA. A completed Python step alone is not proof that Flutter, Kotlin and ARM64 packaging passed.
- No claim of full production acceptance is valid until CI passes on the merged SHA and the user tests the signed app on a real phone.

## Next implementation wave after this branch

1. Complete CI and repair any failures from project/task lifecycle and encrypted backup.
2. Verify database backup/restore on the target phone and add a release-safe migration compatibility policy.
3. Implement local file repository with bounded uploads and safe preview.
4. Implement durable SQLite Agent Run/Approval persistence using pinned Core contracts; keep tool execution disabled until policy enforcement and approval tests pass.
5. Add Activity view backed by audited local events.
6. Implement an embedded MCP integration only after a local, secure Core Tool Gateway adapter is available.
7. Complete voice cancellation/reconnect and Arabic/Sudanese evaluation.
8. Reassess optional cross-device synchronization only as a separate product decision.
