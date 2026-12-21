# RHM Mobile — Notion specification implementation matrix

**Source of truth:** Notion *RHM — Standalone Runtime & AI Provider Gateway Execution Plan (2026-12-15)* and the Master Product/UI/UX specifications.  
**Repository:** `HamoideAbd123/RHM-Mobile-Server`  
**Verification date:** 2026-12-20  
**Verified main SHA:** `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`  
**Application version:** `0.1.14+15`  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

This matrix records implementation evidence, not assumptions. “Merged” means code is present in main and passed the cited automated checks; it does not imply physical-device acceptance. A requirement remains partial while its device, live-provider, security or production-release gates are open.

## Accepted Android deployment decisions

- Flutter UI, Kotlin lifecycle/platform bridges, Chaquopy CPython in-process, FastAPI loopback only, app-private SQLite and file blobs.
- Cloud inference only for Android MVP; do not add Termux/PRoot, Debian, PostgreSQL or Ollama to the Android package.
- Runtime lifetime follows Android app/process lifecycle; no always-on or 24/7 guarantee.
- Device-local provider keys use Android secure storage and are not included in app backups.
- Initial provider order is Gemini → OpenAI → DeepSeek.
- Desktop runtime and optional device synchronization are separately deferred decisions, not Android MVP release blockers.

## Requirement-to-evidence matrix

| Notion requirement | Implementation evidence in main | Code/CI status | Remaining acceptance |
|---|---|---|---|
| Embedded Python / Android runtime | Kotlin host, Chaquopy, embedded FastAPI and ARM64 build pipeline. | Merged; main CI #50478690740 passed. | Cold start, process death, restart, memory and thermal behavior on target phone. |
| FastAPI local service | Embedded FastAPI/Uvicorn bound to 127.0.0.1:8765 with process-local bearer authentication. | Merged; current main CI passed. | Verify loopback-only behavior, authentication and lifecycle on phone. |
| SQLite persistence | App-private SQLite, scoped Core adapter, Alembic migration graph through 0009_android_agent_action_authorizations. | Merged; PR #46 added seeded preservation tests for both migration branches (CI #50465254396). | Real upgrade, interruption recovery and backup/restore drill on phone. |
| Backup/Restore | Encrypted full-app SQLite + local-file blob archive; validator requires one supported Alembic revision and rejects empty/unsupported/multi-head snapshots (PR #49). PR #60 adds explicit full-restore replacement disclosure and a shared native 12–1,024-character passphrase validator with Kotlin/Flutter boundary tests. | Merged; PR #60 exact-head CI and post-merge main CI passed. | Same-phone/clean-install restore, wrong passphrase, tampering, interrupted restore, low-storage and blob-integrity acceptance remain device gates. |
| Conversations / Chat / SSE | ChatService, history, idempotency, project scope, streaming and disconnect cancellation (PR #40). | Merged; PR #40 exact-head CI #50371635955 passed. | Real providers, network interruption, retries and cancellation timing on device. |
| Memory | Local Memory CRUD/search integrated through pinned Core. | Merged baseline. | Provenance, edit/delete and cross-project isolation on device. |
| Projects / Tasks / Activity | CRUD, project context, audited task updates, rename/archive/restore, task deletion and bounded redacted Activity. | Merged baseline. | Physical acceptance, history scope, filtering and audit behavior. |
| Local Files | App-private opaque blob store, safe-content allowlist, size/hash checks and preview/download flow. | Merged baseline. | Document picker, Arabic filenames, low storage and file restore on phone. |
| Provider onboarding | Gemini/OpenAI/DeepSeek plus custom OpenAI-compatible profiles; secure Android credential bridge. PR #48 adds narrow local format hints; ambiguous keys require explicit selection and only one destination validation. | Merged; PR #48 exact-head CI #50465580412 passed. | Live credential add/test/rotate/delete flows; 401/429/quota and secret-redaction checks. |
| Cloud-only provider policy | PR #50 tests cloud provider discovery/routing and asserts Ollama discovery is not invoked or selectable. | Merged; PR #50 exact-head CI #50466730747 passed. | Live provider model discovery and network behavior on device. |
| Provider/model capability registry | Conservative provider-declared metadata; no capability inference from model IDs; cross-provider fallback requires explicit opt-in. | Merged baseline. | Validate real provider catalogs and ensure unsupported capabilities remain unavailable. |
| Agent v1 | PR #26: one freshly confirmed fixed read-only project.context action through Tool Gateway and one cloud summary. PR #47 submits only the authorized context and begins provider I/O with no open SQLAlchemy transaction. | Merged; PR #47 exact-head CI #50464850335 passed. | Real provider, grant revocation, recovery, persisted UI and audit behavior on phone. Not a general AgentLoop or MCP. |
| Voice / speech | PR #40 adds push-to-talk over the Chat/SSE/TTS path with manual transcript review. PR #57 is merged and clarifies that Android on-device recognition is a request, not a guarantee. | PR #40 and #57 merged; PR #57 exact-head CI [#50522942459](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50522942459) passed. | Arabic/Sudanese recognition, on-device processing verification with Wi-Fi/mobile data disabled, installed/missing language behavior, permission handling and lifecycle acceptance. Not full duplex. |
| Signed APK updater | PR #44 adds canonical detached-signed manifest, strict package/platform/ABI/channel/version/hash checks, redirect-hop validation and installed signer-lineage preflight. PR #59 adds a persisted opt-in Wi-Fi-only APK transfer guard with native active-network verification and bounded stream rechecks. | PR #44 exact-head CI #50465011772 and PR #59 exact-head CI [#50527603911](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50527603911) passed; PR #59 merged. | Independent security review, original signer continuity, Wi-Fi/cellular/VPN device testing and update-in-place data preservation remain open. |
| Python static analysis | PR #51 pins Ruff 0.17.8 for Android-owned adapters/migrations/tests/scripts and F821/F823 for the pinned Core Android source slice. | Merged; exact-head CI #50468359976 passed. | Maintain gate on future code changes; CI does not replace review/device acceptance. |
| Stable production release | Release workflow and signed updater code are present; Debug and Production package IDs differ. | Release gate remains blocked. | Confirm original protected signer, stable APK/assets and signed update-in-place with data preserved. |
| MCP tools/resources/prompts | Android MCP transport and general tool execution remain excluded. | Not implemented / deferred. | Separate approved design with allowlists, scoped OAuth, TLS/SSRF controls, revocation, audit and explicit confirmation. |
| Desktop runtime / sync | No desktop host or cross-device sync transport in Android MVP. | Deferred by decision. | Separate product decision, threat model and plan. |
| Local inference / Ollama | Explicitly excluded from Android MVP; provider registry is cloud-only. | Deferred by decision. | Separate capability/performance/security decision, not part of current Android architecture. |

## Agent execution security contract

1. User creates an Agent profile and grants project-scoped read permissions.
2. User creates a planned run and freshly confirms that exact run.
3. Executor accepts no client-supplied tool name or arbitrary arguments.
4. It performs only a fixed project-context read through the pinned Core Tool Gateway.
5. Authorization is bound to owner, project, agent, run, tool, argument digest, policy version and expiry; it is single-use and replay-protected.
6. Owner/project/profile/grant state is revalidated before the read and before provider submission.
7. Only the authorized project-context payload is submitted; unrelated/global memories are not fetched for this request.
8. One active run is allowed; interrupted runs recover as failed rather than being replayed automatically.
9. Provider timeout is bounded. Agent cancellation is cooperative; device interruption latency remains unverified.
10. No MCP, shell, file writes, task/project/Memory writes, external side effects or general AgentLoop.

## CI evidence

- Current main is `1b3c48467d57ad615145e2a1afab84bb64c4bc2b` after PR #60 merged. Post-merge CI [#50530766094](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50530766094) passed all jobs, including Python static analysis, FastAPI/SQLite, signed release tooling, Flutter unit/widget tests and analysis, Kotlin runtime tests, Android ARM64 Debug APK and package identity checks. Debug artifact ID: `17327072555`; package `com.rhm.rhm_mobile.debug`.
- PR #22 custom-provider DNS pinning: merge-head CI [#50240995098](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50240995098) passed; all DNS answers are checked and discovery/chat/stream are pinned to a validated address, with Host/SNI preserved and redirects/proxies disabled.
- PR #44 updater: [#50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772) passed on the exact merged head.
- PR #57 speech privacy disclosure: [#50522942459](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50522942459) passed both exact-head CI jobs; PR merged as `1f3a08d5c4bef4be5a049401b21f24ee750ddfac`. AUD-023 device verification remains required.
- PR #58 backup/restore disclosure and documentation corrections: open candidate; exact-head CI [#50524438496](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50524438496) currently running against `98e80bf208cfe95ed6b82e80998658199d07e612` (Python static analysis passed; Flutter/Android job in progress at documentation time).- PR #46 migration preservation: [#50465254396](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465254396) passed on the exact merged head.
- PR #47 Agent boundary: [#50464850335](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464850335) passed on the exact merged head.
- PR #48 provider key hints: [#50465580412](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465580412) passed on the exact merged head.
- PR #50 cloud-only registry: [#50466730747](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50466730747) passed on the exact merged head.
- PR #51 Ruff gate: [#50468359976](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50468359976) passed on the exact merged head.

## Remaining acceptance gates

Green CI is not proof of physical-device acceptance. Before declaring the Android MVP production-ready, complete the device tests and release gates in [STATUS.md](STATUS.md) and [ROADMAP.md](ROADMAP.md): runtime lifecycle, real providers, Chat/SSE cancellation, PTT, Memory/project isolation, Files, encrypted Backup/Restore, Agent revocation/recovery and a signed update over the existing production installation.

## Deferred requirements and guardrails

Desktop runtime, multi-device synchronization, Tailscale, PostgreSQL continuity, local inference/Ollama, inbound MCP and guaranteed boot-persistent Android server operation are historical or separately deferred requirements, not hidden Android MVP blockers. Do not modify the separate Core repository or migrate its production data as part of this mobile work.

No requirement is complete merely because it appears in Notion or this matrix. It needs code evidence, exact-head automated checks, security review and physical-device acceptance wherever Android behavior, provider credentials, storage or installation is involved.

## Runtime schema reporting hardening — PR #53 (2026-12-19)

| Requirement | Evidence / state | Acceptance boundary |
|---|---|---|
| Runtime SQLite schema reporting must reject an empty or multi-head Alembic state | PR [#53](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/53) makes runtime diagnostics require exactly one supported Android revision (`0009_android_agent_action_authorizations`); migration target, runtime status and backup validation use the shared `ANDROID_SCHEMA_REVISION` constant. | Merged as `ab9d08ed6a590eea252c38457e35dcba2017e0e9`; exact-head CI [#50475737608](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50475737608) passed both jobs. Empty, unsupported and multi-revision states are covered. |

This is consistent with the backup/restore policy requiring exactly one supported Alembic revision. It does not alter migrations or the pinned Core source. Ordinary ChatService transaction-lifetime finding AUD-015 remains open.

## AUD-011 — Cursor pagination for projects and tasks (merged to main, 2026-12-19)

| Requirement | Candidate implementation | Verification gate |
|---|---|---|
| Projects and Tasks lists must not silently stop at the first page | New authenticated `/projects/page` and `/tasks/page` routes use keyset cursors over `(created_at DESC, id DESC)`, page sizes 1–100, and an opaque bounded cursor. Flutter adds typed page DTOs and explicit “load more” controls. Existing `/projects` and `/tasks` array endpoints remain backward-compatible. | Python regression forces equal timestamps and verifies complete traversal without duplicates/omissions for projects and project-filtered tasks; Flutter tests cover API decoding, load-more behavior, refresh failure, project-filter failure and stale-response races. Arabic JSON fixtures use explicit UTF-8 encoding. PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) was squash-merged as `10bbcea2d4edd819c0bdedf789bb126281ec619c`. Candidate-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) passed Python, FastAPI/SQLite, ARM64 wheel, Flutter tests/analysis, Kotlin, Android ARM64 Debug APK and package/permission checks. Main merge CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) passed both jobs. Device pagination/filter/refresh acceptance remains required before production release. |

No schema migration or pinned Core source change is required. Cursor parsing fails closed for malformed values; project/task filtering is applied before the cursor limit.


## Current security and acceptance reconciliation — 2026-12-19

- **AUD-004 custom provider DNS rebinding:** mitigated for the current custom OpenAI-compatible discovery/chat/streaming path by merged PR #22; it is not a general outbound egress policy for future MCP.
- **AUD-023 speech privacy disclosure:** PR #57 is merged with passing exact-head CI; the disclosure does not certify offline microphone processing and remains subject to target-device testing.
- **Backup/restore UX:** PR #58 is an open candidate. It clarifies that restore replaces SQLite and the full local RHM file set while API keys remain excluded/unmodified, and adds widget tests for full-scope disclosure and passphrase bounds. It is not merged; CI is required on the final exact head.
- **Updater security:** PR #44 has merged signed-manifest and redirect/signer-preflight protections. The source-level review is documented in [RELEASE_AND_SIGNING.md](RELEASE_AND_SIGNING.md), but independent third-party security review, confirmation of the original protected signer, a stable signed release and physical update-in-place are still required.
- **Current main automated verification:** [CI #50530766094](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50530766094) passed on exact main SHA `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`. The Debug artifact is not a production release; CI does not replace target-device, live-provider, signer-continuity or update-in-place acceptance.


## Reconciliation — PR #60 and AUD-015 Core review (2026-12-19)

- Mobile main is `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`. PR [#60](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/60) is merged, and post-merge CI [#50530766094](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50530766094) passed all jobs. The workflow uploaded ARM64 Debug artifact `17327072555` for package `com.rhm.rhm_mobile.debug`; application version remains `0.1.14+15` and no production release was published.
- PR #60 clarifies that restore replaces both the app-private SQLite database and local file tree. Records/files created after the backup are not retained; provider API keys remain excluded from backup and unchanged by restore. The Kotlin passphrase boundary is centralized at 12–1,024 characters and covered by boundary/widget tests.
- Core AUD-015 is in separate Draft PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66); current branch tip is `45df1f5ed8dfe8713b025d9f1ab3086eff3bad1e`, with verified code/test head `2cd78229b4b6d430c3c9a36d1bca1f5e7c284462` followed by documentation-only commits. Exact-head Core CI [#50536663010](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50536663010) passed 393 tests and migration 0008 against disposable PostgreSQL 16, including stale-worker lease fencing. This is not merged or deployed and does not change the Mobile Core pin.
- Before Mobile integration, Core migration 0008 must be reconciled with Mobile's independent Android migration chain and backup/restore validator; use a separate reviewed vendor-sync PR. Physical phone acceptance remains open for backup/restore, Wi-Fi/cellular/VPN, offline speech, live providers and production update-in-place.


## Reconciliation — Core AUD-015 verification and Android migration gate (2026-12-20)

- Core PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66) remains Draft/open, not merged or deployed. Current branch tip: `c3602ebf58b47e80cfebd50b432397f53218c7c8`; exact verified code/test head: `df4ada276f1bda70f287a29dda58932b043c81a7`.
- Latest branch-tip CI [#50538089545](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50538089545) passed Ruff, applied Core migration 0008 on disposable PostgreSQL 16, and passed 396 tests in 12.22 seconds. Exact code/test-head CI [#50537911764](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50537911764) also passed 396 tests in 14.85 seconds.
- Core implementation now commits conversation context reads before provider I/O, reserves an expiring per-conversation lease, renews it during streaming, and requires the lease ID/request ID/hash plus a still-unexpired lease for final persistence. Exceptions and disconnects release the owned lease; expired/stale workers cannot persist. Legacy assistant-message provider/model fields are surfaced as `unknown` when absent in replay, POST responses and history, without rewriting the old rows or calling the provider again.
- **Android migration graph is different.** Core `0008_conversation_turn_leases` has parent `0007_device_pairing_sessions`. Android `0008_android_readonly_agent_runtime` has parent `0007_android_local_files`, and Android `0009_android_agent_action_authorizations` follows it. These are unrelated revision IDs and cannot be overlaid by copying Core 0008 into Android.
- Mobile remains pinned to Core `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`, and its Android schema head remains `0009_android_agent_action_authorizations`. The current Android-pinned `Conversation` model has no lease fields, and the current Android `ChatService` still follows the pre-lease lifecycle.
- A future vendor-sync should be a separate reviewed Mobile PR: create an Android-specific SQLite migration after 0009 (proposed revision name: `0010_android_conversation_turn_leases`), update the vendored model/service, and change the shared Android schema revision/backup validator only in the same controlled change. Validate clean install, upgrade from a real 0009 database, repeated initialization, conversation/message preservation, SQLite concurrency, backup/restore and rollback behavior.
- Do not merge Core PR #66 or deploy Core migration 0008 solely based on CI. No personal/production database, Mobile source pin, signing key or release was changed by this reconciliation.


## Reconciliation — Android Conversation Turn Lease candidate (2026-12-21)

- Mobile main remains `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`; exact post-merge CI [#50530766094](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50530766094) passed. The Android lease candidate is not present in main.
- Draft PR [#62](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/62) currently targets main at head `7692f5781aa40ef22bbc9518fb42ae64ab54d843`. It adds the separate Android SQLite revision `0010_android_conversation_turn_leases` after `0009_android_agent_action_authorizations`, without copying Core's PostgreSQL migration 0008 or changing the pinned Core source.
- The PR's new cancellation regression checks partial-stream cancellation, release of all lease columns, non-persistence of partial turns, and retry with the original request UUID.
- Exact-head CI [#50814214203](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50814214203) passed on `7692f5781aa40ef22bbc9518fb42ae64ab54d843`: Python/Ruff, FastAPI/SQLite integration, Flutter tests/analysis, Kotlin tests and Android ARM64 Debug APK build all succeeded. Debug APK artifact ID `17442904919`; it is a test build, not a production release.
- Code/CI status: candidate only; not merged. Acceptance status: target-phone tests and independent review remain open. Do not mark AUD-015 complete based on candidate files or CI alone.
