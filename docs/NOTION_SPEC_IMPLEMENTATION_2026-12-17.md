# RHM Mobile — Notion specification implementation matrix

**Review date:** 2026-12-18  
**Main merge commit:** `e2f1779a1af562e5e8f5dd7f4888f2d04e002095` (PR #22)  
**CI:** [post-merge run #928](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50240995098) — success on the exact main merge SHA  
**Source of truth:** Notion *RHM — Standalone Runtime & AI Provider Gateway Execution Plan (2026-12-15)* and *UI/UX Engineering Specification*.

## Applied Android architecture

- Flutter UI.
- Kotlin Android Runtime Host and native platform integrations.
- Chaquopy-hosted selected Python Core/FastAPI services.
- FastAPI/Uvicorn bound to `127.0.0.1:8765`, protected by a process-local bearer token.
- SQLAlchemy SQLite adapter and app-private database/storage.
- Cloud AI provider APIs only; no local Ollama inference in the Android MVP.
- No Termux/PRoot/PostgreSQL dependency, laptop dependency, boot-start or 24/7 runtime promise.
- Device-to-device synchronization is deferred/optional.

## Requirement-to-code and acceptance matrix

| Requirement | Main implementation evidence | Status | Remaining acceptance |
|---|---|---|---|
| Embedded runtime and SQLite | Kotlin host, Chaquopy, embedded FastAPI, loopback boundary, app-private SQLite, migrations 0001–0007 | Merged | Physical cold start/stop, process death, persistence and upgrade tests |
| Conversations and Chat | Core ChatService, conversation CRUD/history, request idempotency, project scope and SSE | Merged | Network interruption, retry, stop/cancellation semantics and phone acceptance |
| Memory | Core Memory service and authenticated CRUD/search routes | Merged | Provenance UX, edit/delete persistence and cross-project isolation on device |
| Projects | List/create, project context, rename, archive/restore and conversation-scope propagation | Merged | Duplicate-name, archived-project and historical-conversation acceptance |
| Tasks | List/create/status/update, description clearing and confirmed delete | Merged | Status/priority/delete/audit acceptance on device; unsupported due date/assignment/recurrence are not claimed |
| Cloud providers | Built-in Gemini/DeepSeek/OpenAI profiles, dynamic onboarding, custom OpenAI-compatible registry and secure credential bridge; custom-provider DNS pinning, Host/SNI preservation, redirects/proxies disabled | Merged; PR #24 adds provider-declared model metadata and adapter feature contract, not merged | Live Gemini/OpenAI/DeepSeek credentials, quota/network failures and phone acceptance |
| Activity | Authenticated, filtered/paginated feed with payload redaction and Flutter Activity screen | Merged | Event coverage, pagination and redaction acceptance on phone |
| Local Files | SQLite metadata, opaque app-private blobs, allowlist, 10 MiB limit, MIME/signature validation, SHA-256 and previews | Merged | Document picker, Arabic filenames, PDF handoff, low storage and process interruption |
| Encrypted app backup/restore | SQLite snapshot plus local file blobs, AES-256-GCM/PBKDF2, manifest/schema/hash verification and recovery journal | Merged | Same-device and clean-install restore; wrong password, tampering, process death, low storage and 256 MiB boundary |
| Agent control plane | Profiles, explicit project grants, planned runs, approval records and validated DAG plans | Control plane merged; PR #25 proposes one confirmed project.context read-only execution path, not merged | Exact-head CI, review of one-use authorization/project-only privacy, device tests; general AgentLoop remains deferred |
| MCP and Tool Gateway | Core contracts exist; Android transport/registry/invocation not mounted | Not implemented | Read-only pilot only after Tool Gateway allowlists, approvals, credential isolation, OAuth/scopes as applicable and audit |
| Voice | Android STT/TTS, local audio library, voice diagnostics and chat SSE | Partial | Full-duplex transport, VAD, provider cancellation, reconnect, recovery and Arabic/Sudanese quality measurements |
| APK update discovery and installer | Signed production workflow, foreground/background WorkManager discovery, resumable/progress-aware download, SHA-256 verification and Android installer handoff | Merged baseline | Stable release/signing verification, independently authenticated manifest, rollback and physical update-in-place/data-preservation acceptance |
| Desktop runtime and multi-device sync | Older architecture concepts only; not part of Android standalone MVP | Deferred | Separate product decision; do not block Android MVP |

## Security and data invariants

- Local API accepts loopback peers only; no LAN or public listener.
- API routes require the process-local bearer token; diagnostics do not reveal it.
- Provider credentials are held in platform secure storage and process memory only; never in Git, logs, SQLite, Notion or app backup archives.
- Custom provider URLs require HTTPS and public hostnames; DNS answers are validated and the selected IP is pinned while the configured hostname is preserved for HTTP Host and TLS SNI. Redirects and environment proxies are disabled for this transport.
- File paths use opaque generated keys; user-provided filenames are never used as filesystem paths.
- Backups exclude provider keys and process tokens. Restore validates authenticated encryption, manifest, hashes, SQLite integrity and supported migration revision before replacing live data.
- Agent approval records are not execution authorization tokens; execution must revalidate grants and approval state immediately before each side effect.
- No direct source or schema changes are made to the separate Core repository.

## Validation and release boundary

- PR #22 merged into main as `e2f1779a1af562e5e8f5dd7f4888f2d04e002095`.
- Exact post-merge CI run #928 passed all Python, Flutter, Kotlin, Android ARM64 debug build, package identity and artifact upload steps.
- A successful debug CI artifact is not a stable production release.
- Latest-release endpoint returned 404 on 2026-12-18; `mobile/pubspec.yaml` remains `0.1.14+15`.
- Do not claim production release acceptance until the signed stable APK/checksum assets exist and the physical-phone update-in-place tests pass.

## Active PRs and exact-head checks

- PR #23: documentation synchronization; includes corrections to architecture, release signing and automatic-update documentation.
- PR #24: provider model capability registry; exact-head CI run [#958](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50248321028) passed on the last verified head, but the PR is not merged and physical provider acceptance remains.
- PR #25: bounded read-only Agent runtime; current head `591a8ca7d6157fd5f105db70560e16ee2e0e0138`; exact-head CI run [#963](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50258271791) is in progress. The candidate disables global-memory search for Agent completion and tests that only the explicitly granted project's context reaches the provider.

PR #25 is a single read-only project-context slice, not general AgentLoop or MCP. CI and human review must pass before merge; physical-device acceptance remains separate.

## Next implementation wave

1. Complete target-phone acceptance for embedded runtime, SQLite, local files, encrypted backup/restore, provider calls and signed update behavior.
2. Close Provider Gateway P0–P4: adapter/model capabilities, secure credential UX, Gemini first, then OpenAI and DeepSeek with live acceptance.
3. Complete AgentLoop only after bounded scheduling, crash recovery and execution-time grant/approval revalidation are tested.
4. Integrate MCP only through the Core Tool Gateway, beginning with an isolated read-only GitHub pilot.
5. Complete voice cancellation/reconnect and Arabic/Sudanese quality acceptance.
6. Finish Update Manager hardening: signed manifest, resumable downloads, WorkManager policy, release channels and rollback.
7. Reassess desktop runtime or multi-device synchronization only as separate, optional work.

## Definition of done

A feature is done only when its behavior is tested, failure/permission/offline states are explicit, secrets and private content stay protected, RTL/LTR and accessibility are checked, CI passes on the exact commit, documentation is current, and physical-device acceptance is recorded for Android-specific behavior.
