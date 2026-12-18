# RHM Mobile — Notion specification implementation matrix

**Source of truth:** Notion *RHM — Standalone Runtime & AI Provider Gateway Execution Plan (2026-12-15)* and the Master Product/UI/UX specifications.  
**Repository:** `HamoideAbd123/RHM-Mobile-Server`  
**Verification date:** 2026-12-18  
**Main SHA:** `5133a06ae4967de435cd563ad5e3624d824f7f44`  
**Current app version:** `0.1.14+15`

This matrix records implementation evidence rather than approval intent. CI completion is not physical-device acceptance. Features remain Partial until required device/provider/security acceptance is recorded.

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
| Embedded Python / Android runtime | Kotlin host, Chaquopy, ARM64 wheel and Debug APK pipeline; main baseline CI #995 passed | Merged baseline | Cold start, process death, restart, memory/thermal behavior on target phone |
| FastAPI local service | Embedded FastAPI/Uvicorn bound to 127.0.0.1:8765 with process-local bearer token | Merged baseline | End-to-end phone test, host/peer rejection, lifecycle |
| SQLite | App-private SQLite and migrations; Agent v1 migrations 0008/0009 are merged with PR #26 | Merged baseline | Upgrade, interrupted migration, backup/restore on phone |
| Conversations / Chat / SSE | ChatService, history, idempotency, project scope and SSE adapter | Merged baseline | Real providers, network interruption, retry and Stop PR #32 exact-head CI/device acceptance |
| Chat Stop / provider cancellation | PR #32 propagates a cancellation token through Flutter, FastAPI, Core and streaming adapters; removes partial assistant output and prevents late commit | Candidate / CI passed | Exact-head CI #1034 passed all stages; code/security review and actual Android/provider interruption latency/device acceptance remain |
| Memory | Local Memory CRUD/search integrated through pinned Core | Merged baseline | Provenance, edit/delete and cross-project isolation on device |
| Projects / Tasks | CRUD, project context, audited task updates; rename/archive/restore and delete | Merged baseline | Physical acceptance, historical conversation scope and audit behavior |
| Provider onboarding / credential bridge | Built-in and custom provider management with Android secure storage boundary | Merged baseline | Live key-add/test/delete/rotate flows and secret redaction |
| Provider/Model registry | PR #24 merged: declared model metadata, actual adapter feature descriptor, model IDs not used to infer capabilities; Gemini/OpenAI/DeepSeek order; opt-in fallback | Merged baseline | Real provider model catalogs, 401/429/quota, timeout, SSE and no unexpected fallback |
| Activity feed | Authenticated, filtered/paginated and redacted Activity reader | Merged baseline | Event coverage, pagination and privacy redaction on phone |
| Local Files | App-private opaque blob store, allowlisted 10 MiB passive files, MIME/signature and hash checks, safe previews | Merged baseline | Document picker, Arabic filenames, low storage, PDF preview and file restore |
| Encrypted Backup/Restore | Full SQLite + file blob archive, AES-256-GCM/PBKDF2, manifest/hash/schema validation, recovery journal/copy | Merged baseline | Wrong passphrase, tamper, process death, clean install, blob consistency on phone |
| Agent profiles/grants/plans | SQLite control plane, owner/project grants, bounded DAG definitions and approval records | Merged baseline | Device persistence and confirmation UX |
| Android Agent execution | PR #26 merged: one fixed `project.context` read, one-use authorization, fresh confirmation, grant revalidation under SQLite writer lock, recovery, project-only context and bounded summary | Merged baseline | Device acceptance of confirmation, revocation race, process recovery and provider cancellation. Not general AgentLoop/MCP |
| Voice / speech | Main has speech/TTS plugins and audio library. PR #34 adds bounded push-to-talk dictation and diagnostics | Partial / candidate | Exact-head CI #1039, microphone permission, offline models, Arabic/Sudanese transcription, interruption and device accessibility |
| MCP tools/resources/prompts | Flutter MCP screen/API artifacts exist, but embedded Android allowlist excludes `mcp`; no Python MCP transport/server or Android remote GitHub pilot. Test `more_tab_availability_test.dart` asserts MCP unavailable in embedded mode | Not implemented in embedded Android | Design after Agent acceptance; read-only GitHub pilot via pinned Tool Gateway, scoped OAuth/TLS, revocation, owner/project auth, untrusted-output handling and audit |
| Automatic APK update | Main has stable discovery, foreground/WorkManager checks, progress, cancel/resume, checksum and installer handoff | Merged baseline | PR #29 signed manifest and installed signer preflight; device update-in-place and data preservation |
| Signed release metadata | PR #29 adds canonical manifest, APK-bound SHA256, detached signature using production APK key and candidate signer check | Candidate / not merged | Exact-head CI #1042, protected secret/keystore verification and real update-in-place |
| Stable production release | Main version 0.1.14+15; no verified stable release assets with signed manifest | Blocked by release gate | Original signer/keystore, protected secrets, phone acceptance and data preservation |
| Desktop runtime | No desktop host in the Android repository baseline | Deferred by decision | Separate product decision and resource-appropriate desktop plan |
| Multi-device synchronization | Not an Android MVP prerequisite; no sync transport implemented | Deferred by decision | Separate opt-in design, device identity, conflict rules, secret exclusion and independent tests |
| Local inference / Ollama | Excluded from Android MVP | Deferred by decision | Separate capability/performance/security decision |

## Agent execution security contract

The merged Android Agent v1 is a narrow vertical slice:

1. User creates an Agent profile and grants `project.read` / `project.context` for one project.
2. User creates a planned run and confirms that exact run afresh.
3. The executor accepts no client-supplied tool name or arbitrary arguments.
4. It performs only a fixed project-context read through the pinned Core Tool Registry/Tool Gateway.
5. Run authorization is bound to owner, project, agent, run, exact tool, argument digest, policy version and expiry; it is single-use and replay-protected.
6. Project/profile/grant scope is revalidated before the read and before provider submission; SQLite writer-lock serialization prevents a revocation race through dispatch.
7. Only the explicitly authorized project's context is sent to the cloud provider; global memories are excluded.
8. One active run is allowed; interrupted runs recover as failed, not automatically replayed.
9. Provider timeout is capped; late results are discarded.
10. No MCP, shell, file writes, task/project/memory writes, external actions or general AgentLoop.

## CI evidence and open gates

- Main baseline CI #995 passed on earlier main commit `2a2d80f`; Agent PR #26 full CI #1000 passed on earlier candidate `d381782`. Exact final Agent head had newer regression test; run #1011 was still pending at last observation.
- Chat Stop PR #32 exact head `77058ed`: CI #1034 completed successfully, including Python/FastAPI/SQLite, ARM64 wheel, Flutter tests/analyze, Kotlin, Debug APK build, package identity and artifact upload.
- Voice PR #34 exact head `67cba03`: CI #1039 passed Python/FastAPI/SQLite, ARM64 wheel, Flutter tests/analyze; Kotlin in progress at last observation. It depends on PR #32.
- Updater PR #29 exact head `5555874`: CI #1042 was running after removal of a duplicate typed_data import. Prior #1036 passed Flutter tests but failed analyze due to that duplicate import.
- Debug APK package is `com.rhm.rhm_mobile.debug`; production package is `com.rhm.rhm_mobile`. Do not install Debug as an update to Production.
- PR #29's signed manifest is a proposal until merged, built with protected production credentials and verified on device.
- No stable release tag until production signer continuity, phone acceptance and data-preserving update-in-place are documented.

## Physical Android acceptance — still required

1. Runtime lifecycle, process death, safe restart, low-memory, battery and thermal behavior.
2. SQLite persistence/migrations across upgrade; Chat/history/SSE/Stop/retry; Memory and project isolation.
3. Projects/Tasks, Activity filtering and audit redaction.
4. Files with Arabic filenames, PDF preview, low storage and deletion.
5. Encrypted backup/restore on same and clean install; wrong passphrase, tampering, process interruption, file-blob integrity and recovery copy.
6. Live providers, model catalog, authentication/quota/network/timeout and no unexpected fallback.
7. Agent confirmation, project-only context, grant revocation, recovery and cancellation.
8. Push-to-talk permission, offline model availability, Arabic/Sudanese recognition, interruptions and accessibility.
9. Signed update-in-place preserving SQLite, files, secure credentials and preferences.

## Deferred and security guardrails

Desktop runtime, cross-device sync, Tailscale, PostgreSQL continuity, local Ollama, full duplex/Realtime voice, continuous listening, inbound MCP and Android 24/7 operation are separate future decisions. They require explicit approval, threat model and acceptance plan. No requirement is complete only because it is approved or documented; it needs source evidence, tests, exact-head CI, code/security review and device acceptance wherever relevant.
