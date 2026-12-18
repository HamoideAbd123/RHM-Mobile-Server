# RHM Mobile — Notion specification implementation matrix

**Source of truth:** Notion *RHM — Standalone Runtime & AI Provider Gateway Execution Plan (2026-12-15)* and the Master Product/UI/UX specifications.  
**Repository:** `HamoideAbd123/RHM-Mobile-Server`  
**Verification date:** 2026-12-18  
**Main SHA:** `2a2d80ffe9f4b33f8bef092e21898288d3a32cf6`  
**Current app version:** `0.1.14+15`

This matrix records evidence rather than approval intent. CI completion is not physical-device acceptance. A feature remains Partial until its required device/provider/security acceptance is recorded.

## Accepted Android deployment decisions

- Flutter UI, Kotlin lifecycle/platform bridges, Chaquopy CPython in-process, FastAPI loopback only, app-private SQLite and file blobs.
- Cloud inference only for Android MVP; do not migrate Termux/PRoot, Debian, PostgreSQL or Ollama into the Android package.
- Runtime lifetime follows Android app/process lifecycle; no always-on or 24/7 guarantee.
- Device-local provider keys are stored in secure platform storage and are not synced by default.
- Gemini → OpenAI → DeepSeek is the accepted initial provider order.
- Desktop runtime and optional device synchronization are separately deferred decisions, not Android MVP release blockers.

## Requirement-to-evidence matrix

| Notion requirement | Current implementation evidence | Status | Remaining acceptance |
|---|---|---|---|
| Embedded Python / Android runtime | Kotlin host, Chaquopy, Android ARM64 wheel and Debug APK pipeline; main CI #995 passed | Merged baseline | Cold start, process death, restart, memory/thermal behavior on target phone |
| FastAPI local service | Embedded FastAPI/Uvicorn bound to 127.0.0.1:8765 with process-local bearer token | Merged baseline | End-to-end phone test, host/peer rejection, runtime lifecycle |
| SQLite | App-private SQLite and migrations through main's supported schema; agent candidate adds 0008/0009 | Merged baseline / candidate extension | Real upgrade, interrupted migration, backup/restore on phone |
| Conversations / Chat / SSE | ChatService, history, idempotency, project scope and SSE adapter | Merged baseline | Real providers, network interruption, retry and cancellation behavior |
| Memory | Local Memory CRUD/search integrated through pinned Core | Merged baseline | Provenance, edit/delete and cross-project isolation on device |
| Projects / Tasks | CRUD, project context, audited task updates; rename/archive/restore and delete | Merged baseline | Physical acceptance, historical conversation scope and audit behavior |
| Provider onboarding / credential bridge | Built-in and custom provider management with Android secure storage boundary | Merged baseline | Live key-add/test/delete/rotate flows and confirm secret redaction |
| Provider/Model registry | PR #24 merged: declared model metadata, actual adapter feature descriptor, model ids not used to infer capabilities; Gemini/OpenAI/DeepSeek order; opt-in fallback | Merged baseline | Real provider model catalogs, 401/429/quota, timeout, SSE and no unexpected billable fallback |
| Activity feed | Authenticated, filtered/paginated and redacted Activity reader | Merged baseline | Event coverage, pagination and privacy redaction on phone |
| Local Files | App-private opaque blob store, allowlisted 10 MiB passive files, MIME/signature and hash checks, safe previews | Merged baseline | Document picker, Arabic filenames, low storage, PDF viewer and file restore |
| Encrypted Backup/Restore | Full SQLite + file blob archive, AES-256-GCM/PBKDF2, manifest/hash/schema validation and recovery copy | Merged baseline | Wrong passphrase, tamper, process death, clean install and blob consistency |
| Agent profiles/grants/plans | SQLite control plane, owner/project grants, bounded DAG definitions and approval records | Merged baseline | Device persistence and confirmation UX |
| Android Agent execution | PR #26 candidate: one fixed `project.context` read, one-use run authorization, fresh confirmation, revalidation, recovery, project-only context and bounded summary | Candidate / not merged | Exact-head CI #996, security review and phone acceptance. Not general AgentLoop or MCP |
| Voice / speech | Speech-to-text/text-to-speech plugins, audio library and chat SSE | Partial | Full-duplex transport, VAD, upstream cancellation, reconnect/recovery and Arabic/Sudanese evaluation |
| MCP tools/resources/prompts | No embedded Android MCP transport/registry or remote GitHub pilot in main | Not implemented | Design only after Agent gate; read-only GitHub pilot via pinned Tool Gateway, strict allowlists/OAuth/TLS/revocation/audit |
| Automatic APK update | Stable discovery, foreground/WorkManager checks, progress, cancel/resume, checksum and installer handoff | Merged baseline | Signed release manifest, signer continuity, update-in-place, storage/network/process-death phone tests |
| Stable production release | Release workflow exists; main version 0.1.14+15; no verified stable APK/checksum release currently | Blocked by release gate | Original signer fingerprint/keystore, protected secrets, phone acceptance, exact release CI and assets |
| Desktop runtime | No desktop host in this Android repository baseline | Deferred by decision | Separate product decision and resource-appropriate desktop plan |
| Multi-device synchronization | Not an Android MVP prerequisite; no sync transport implemented | Deferred by decision | Separate opt-in design, device identity, conflict rules, secret exclusion and independent tests |
| Local inference / Ollama | Excluded from Android MVP | Deferred by decision | Separate capability/performance/security decision |

## Agent execution security contract

The Android candidate is intentionally a narrow vertical slice:

1. User creates an Agent profile and grants `project.read` / `project.context` for one project.
2. User creates a planned run and confirms that exact run afresh.
3. The executor accepts no client-supplied tool name or arbitrary arguments.
4. It performs only a fixed project-context read through the pinned Core Tool Registry/Tool Gateway.
5. Run authorization is bound to owner, project, agent, run, exact tool, argument digest, policy version and expiry; it is single-use and replay-protected.
6. Project/profile/grant scope is revalidated before the read and before provider submission.
7. Only the explicitly authorized project's context is sent to the cloud provider; global memories are excluded.
8. One active run is allowed; interrupted runs recover as failed, not automatically replayed.
9. Provider call timeout is capped; cancellation is cooperative while an HTTP request is in flight and does not yet abort the transport immediately.
10. No MCP, shell, file writes, task/project/memory writes, external actions or general AgentLoop.

## CI and release evidence

- Main exact commit `2a2d80f`: CI #995 passed all configured Python/FastAPI/SQLite, Flutter, Kotlin, wheel, ARM64 Debug APK, package identity and artifact upload steps.
- Agent candidate exact commit `3423dbd`: PR #26 CI #996 was in progress at the time of this matrix update; only completion on this exact head counts as CI acceptance.
- A Debug APK uses `com.rhm.rhm_mobile.debug`; production is `com.rhm.rhm_mobile`. Do not install Debug as an update to Production.
- SHA-256 sidecar downloaded from the same release source is an integrity check, not independent publisher authentication. Add signed release-manifest verification before claiming publisher-authenticated updates.
- No stable release tag until original production signing continuity, phone acceptance and data-preserving update-in-place have been verified.

## Deferred requirements and guardrails

Older Notion material describing Termux-managed Debian/PostgreSQL, laptop-first deployment, Tailscale or boot-started Android services is historical for this Android product. Desktop runtime and cross-device sync remain separately deferred. Do not change the separate Core repository or existing Termux/PostgreSQL environment in this mobile work.

No requirement is complete merely because it is approved or described. It must have source evidence, tests, exact-head CI, security review and physical-device acceptance wherever Android behavior, provider credentials, storage or installation is involved.
