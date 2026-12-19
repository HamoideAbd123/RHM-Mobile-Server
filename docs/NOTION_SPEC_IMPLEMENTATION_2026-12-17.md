# RHM Mobile — Notion specification implementation matrix

**Source of truth:** Notion *RHM — Standalone Runtime & AI Provider Gateway Execution Plan (2026-12-15)* and the Master Product/UI/UX specifications.  
**Repository:** `HamoideAbd123/RHM-Mobile-Server`  
**Verification date:** 2026-12-19  
**Main SHA:** `ca7f6049c927dabf63a4e0292d60f1c84a76d289`  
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
| Conversations / Chat / SSE | ChatService, history, idempotency, project scope and SSE; PR #40 integrates cancellation from client disconnect through HTTPX provider response close | Merged baseline | Real providers, network interruption, cancellation races and interruption latency on device |
| Memory | Local Memory CRUD/search integrated through pinned Core | Merged baseline | Provenance, edit/delete and cross-project isolation on device |
| Projects / Tasks | CRUD, project context, audited task updates; rename/archive/restore and delete | Merged baseline | Physical acceptance, historical conversation scope and audit behavior |
| Provider onboarding / credential bridge | Built-in and custom provider management with Android secure storage boundary | Merged baseline | Live key-add/test/delete/rotate flows and confirm secret redaction |
| Provider/Model registry | PR #24 merged: declared model metadata, actual adapter feature descriptor, model ids not used to infer capabilities; Gemini/OpenAI/DeepSeek order; opt-in fallback | Merged baseline | Real provider model catalogs, 401/429/quota, timeout, SSE and no unexpected billable fallback |
| Activity feed | Authenticated, filtered/paginated and redacted Activity reader | Merged baseline | Event coverage, pagination and privacy redaction on phone |
| Local Files | App-private opaque blob store, allowlisted 10 MiB passive files, MIME/signature and hash checks, safe previews | Merged baseline | Document picker, Arabic filenames, low storage, PDF viewer and file restore |
| Encrypted Backup/Restore | Full SQLite + file blob archive, AES-256-GCM/PBKDF2, manifest/hash/schema validation and recovery copy | Merged baseline | Wrong passphrase, tamper, process death, clean install and blob consistency |
| Agent profiles/grants/plans | SQLite control plane, owner/project grants, bounded DAG definitions and approval records | Merged baseline | Device persistence and confirmation UX |
| Android Agent execution | PR #26 merged: one fixed `project.context` read, one-use run authorization, fresh confirmation, grant revalidation, recovery, project-only context and bounded summary | Merged baseline / phone acceptance pending | Real-provider execution, revocation, process recovery, persisted run UI and audit redaction on target phone. Not general AgentLoop or MCP |
| Voice / speech | Existing STT/TTS/audio library plus merged PTT in PR #40 using speech_to_text 7.3.0, interim transcript review, offline on-device option and existing Chat/SSE/TTS | Partial | PTT phone tests, Arabic/Sudanese evaluation, offline language verification and lifecycle/privacy acceptance; full-duplex/VAD/WebSocket/WebRTC still not implemented |
| MCP tools/resources/prompts | No embedded Android MCP transport/registry or remote GitHub pilot in main | Not implemented | Design only after Agent gate; read-only GitHub pilot via pinned Tool Gateway, strict allowlists/OAuth/TLS/revocation/audit |
| Automatic APK update | Main contains stable discovery, foreground/WorkManager checks, progress, cancel/resume, checksum and installer handoff. PR #44 adds detached signed manifest, platform/ABI/channel/minimum-version/dependencies, JKS/PKCS12 signer tests and installed signer-lineage preflight. | Merged baseline / security candidate | Exact-head CI and security review, production signer continuity, update-in-place and preservation of SQLite/files/secure keys on device |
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

- Main exact commit `ca7f6049c927dabf63a4e0292d60f1c84a76d289`: Agent v1 PR #26 and Chat/PTT PR #40 are merged.
- PR #40 is merged and exact-head CI #50371635955 passed Chat/SSE cancellation and push-to-talk.
- PTT is integrated in PR #40 using the pinned speech_to_text 7.3.0 API; phone-level Arabic/Sudanese and offline-recognition acceptance remains open.
- PR #44 exact head `bcc11e7fdef64f29468e1a7e01858c8f01f13cbe`: run [#50389672221](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50389672221) is in progress. All automated gates passed: FastAPI/SQLite, canonical manifest generation, JKS/PKCS12 signer tests, ARM64 wheel, Flutter, Kotlin, APK/package checks and artifact upload.
- A Debug APK uses `com.rhm.rhm_mobile.debug`; production is `com.rhm.rhm_mobile`. Do not install Debug as an update to Production.
- SHA-256 from the same release source is only an integrity check. PR #44 proposes a detached signed release manifest with platform/ABI/channel/minimum-version metadata; it remains a candidate until exact-head CI, review and production-device update-in-place tests pass.
- No stable release tag until original signer continuity, physical-device acceptance and data-preserving update-in-place have been verified.

## Deferred requirements and guardrails

Older Notion material describing Termux-managed Debian/PostgreSQL, laptop-first deployment, Tailscale or boot-started Android services is historical for this Android product. Desktop runtime and cross-device sync remain separately deferred. Do not change the separate Core repository or existing Termux/PostgreSQL environment in this mobile work.

No requirement is complete merely because it is approved or described. It must have source evidence, tests, exact-head CI, security review and physical-device acceptance wherever Android behavior, provider credentials, storage or installation is involved.


## Verified continuation addendum — 2026-12-18

| Requirement | Current state | Evidence / gate |
|---|---|---|
| Agent v1 read-only execution | Merged in main via PR #26 | Exact PR CI #1011 passed. Target-device grant revocation, real provider, process recovery and persisted UI acceptance still open. |
| Chat/SSE provider cancellation | Merged in PR #40 | Exact-head CI #50371635955 passed; physical-device interruption latency and network-loss races remain open. |
| Push-to-talk dictation | Integrated in PR #40 | Uses speech_to_text 7.3.0, manual transcript review and no silent offline-to-online fallback. PTT is not full-duplex; device testing for Arabic/Sudanese, offline language packs and permissions remains. |
| Signed update metadata and signer continuity | Candidate PR #44 | Detached signature, strict platform/ABI/channel/minimum-version metadata and signer-lineage preflight; exact-head run #50389672221 in progress. Production release and actual update-in-place remain blocked by device gates. |
| Android MCP client/server | Still hidden / not implemented in Android runtime | The Android pinned Core slice includes Tool Gateway/Registry but not MCP Host/server modules. A read-only GitHub pilot requires allowlists, HTTPS/SSRF controls, scoped credentials, revocation and audit first. |

Older PR #25/#28/#30/#33 branches are superseded and closed; current replacements are #31/#35. A requirement is not marked complete by a green CI job alone when it also needs phone, provider credential, signing or privacy acceptance.


## Verified continuation addendum — 2026-12-18 (PR #40 and signed updater candidate)

| Requirement | Current state | Evidence / remaining gate |
|---|---|---|
| Chat/SSE cancellation | Merged in PR #40 | Exact-head CI [#50371635955](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50371635955) passed. Physical-device cancellation latency and network-interruption tests remain. |
| Push-to-talk | Integrated in PR #40; still partial voice | Pinned speech_to_text 7.3.0, transcript review before send and optional on-device recognition. Test Arabic/Sudanese quality, offline languages, permission revocation and foreground/background transitions on device. Not full-duplex. |
| Custom provider DNS pinning | Merged with the workspace/provider security work | All DNS answers must be globally routable; the selected IP is pinned while Host/SNI retain the provider hostname; redirects and environment proxies are disabled. Live provider/device checks remain. |
| Signed APK release metadata | Candidate PR #44 | Current head `bcc11e7fdef64f29468e1a7e01858c8f01f13cbe`; exact-head run [#50389672221](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50389672221) passed all automated CI jobs. Python/FastAPI/SQLite, canonical manifest and JKS/PKCS12 signing tests passed; Android wheel/Flutter/Kotlin/ARM64 APK stages remain pending. |
| Production update acceptance | Blocked by explicit release gate | Must verify the original installed production signer, protected release secrets and update-in-place preservation of SQLite, local files, secure provider credentials and preferences. No stable release is authorized yet. |

PR #40 supersedes the earlier Chat/PTT candidate branches. PR #44 supersedes the older updater PR #42. Green CI alone is not physical-device acceptance.


## Exact-head verification refresh — 2026-12-19

| Item | Verified result | Still required |
|---|---|---|
| Main CI | Run [#50373350839](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50373350839) passed on main `ca7f6049c927dabf63a4e0292d60f1c84a76d289`. | Physical-device acceptance is separate. |
| Signed updater candidate | PR #44 head `bcc11e7fdef64f29468e1a7e01858c8f01f13cbe`; exact-head run [#50389672221](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50389672221) passed all automated jobs, including Python/FastAPI/SQLite, signer tests, Flutter, Kotlin and ARM64 Debug APK packaging. | Independent source/security review, production signing-key continuity and update-in-place data-preservation test on the target phone. PR remains open/unmerged. |
| Stable production release | No production release is certified by these CI runs. | Do not tag or publish until target-phone acceptance and original signer continuity are evidenced. |


## Engineering hardening evidence — 2026-12-19

| Requirement / finding | Candidate evidence | Exact-head state | Remaining acceptance |
|---|---|---|---|
| Updater redirect trust boundary | PR #44 validates every HTTPS redirect hop against host and port allowlists; adds nonstandard-port redirect regression. | Head `89f6be3f833555099e562099e81013d9f89d9efd`; run [#50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772) queued. | Full CI, security review and production update-in-place on target phone. |
| Python static analysis | PR #45 adds Ruff 0.17.8 for Android-owned adapters/tests/scripts plus F821/F823 on pinned Core Android source. | Head `80ead3725f627f28456e433fda0457b918528437`; Ruff jobs passed, host suite passed; run [#50464565134](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464565134) remains in progress. | Remaining ARM64, Flutter, Kotlin and APK gates; physical-device acceptance. |
| SQLite migration preservation | PR #46 seeds a pre-existing conversation/message/memory at `0002_conversations_preferences` and verifies rows survive merge to revision `0009`. | Head `11f9561275b95fd05b48f3a048b5ca5e3dd44939`; host suite passed in [#50464309777](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464309777); remaining CI in progress. | Full CI and physical-device interrupted-upgrade/backup/restore. |
| Agent project-context boundary | PR #47 uses only the approved Tool Gateway context result, disables extra memory lookup, and asserts no open DB transaction at provider invocation. | Head `b80311c4450e71c4b5398dd6aaa0da8c6160d783`; host suite passed in [#50464850335](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464850335); remaining CI in progress. | Full CI, grant revocation and provider/cancellation tests on device. |

These PRs are candidates and remain unmerged. The existing Core source pin and production data are unchanged.


## Engineering verification update — 2026-12-19 (PRs #44–#49)

- **PR #44 — signed updater:** head `89f6be3f833555099e562099e81013d9f89d9efd`; full exact-head CI passed in [run #50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772), including host tests, release-manifest/JKS/PKCS12 signing checks, Flutter, Kotlin, ARM64 Debug APK, package identity and artifact upload. The added test rejects a redirect to an allowlisted GitHub CDN on port 8443 before contacting it. PR remains open/unmerged.
- **PR #45 — Python static analysis:** head `80ead3725f627f28456e433fda0457b918528437`; full exact-head CI passed in [run #50464565134](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464565134), including the pinned Ruff 0.17.8 checks and all Android build/test gates. PR remains open/unmerged.
- **PR #46 — SQLite migration preservation:** head `899d0a903a5fa1141c64929186abec2c676a6cda`; full exact-head CI passed in [run #50465254396](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465254396). Tests seed pre-existing Memory, Conversation and ConversationMessage rows on both Alembic sibling branches and verify the rows/quality metadata survive the merge to revision `0009_android_agent_action_authorizations`. PR remains open/unmerged.
- **PR #47 — Agent prompt and transaction boundary:** head `b80311c4450e71c4b5398dd6aaa0da8c6160d783`; full exact-head CI passed in [run #50464850335](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464850335). The provider prompt uses only the approved Tool Gateway project context, excludes extra global-memory search, and tests that no SQLAlchemy transaction is open when the provider request starts. PR remains open/unmerged.
- **PR #48 — safe API-key hints:** head `cc15b7e5fb9fb5e2003d92b5566440c2c5c6318f`; pure local format classification recognizes Gemini-like `AIza` and OpenAI project-key `sk-proj-` hints, while generic/unknown/case-mismatched keys remain ambiguous and require explicit provider selection. Exact-head CI [run #50465580412](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465580412) has passed the Python integration, ARM64 wheel, Flutter tests/analyze and Kotlin tests; ARM64 APK/package/artifact gates remain in progress. PR remains open/unmerged.
- **PR #49 — SQLite backup revision integrity:** latest head `a227bfd00796e7ffea23565ca6f0d45296b3d1e7` now requires exactly one supported Alembic revision in a backup snapshot. Its test also calls the public restore entry point with a multi-revision snapshot and asserts the live database remains integral and retains one revision after rejection. Exact-head CI [run #50466431376](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50466431376) is running; the earlier run on the prior head was superseded and cancelled. PR remains open/unmerged.

All results above are CI evidence only. No physical-device, live-key, encrypted backup/restore drill, or production update-in-place acceptance is claimed.
