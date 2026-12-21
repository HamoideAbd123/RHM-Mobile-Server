# RHM Mobile Server roadmap

**Review date:** 2026-12-20  
**Main SHA:** `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`  
**App version:** `0.1.14+15`  
**Product scope:** standalone Android runtime, app-private SQLite and cloud AI inference.

## Product architecture

- Flutter owns the user interface and navigation.
- Kotlin owns Android lifecycle, secure native bridges, notifications, updater and platform integration.
- Chaquopy hosts CPython in-process; the selected FastAPI/Core slice runs inside the app.
- FastAPI binds only to `127.0.0.1:8765` and uses a process-local bearer token.
- SQLite and file blobs stay in Android app-private storage.
- Inference uses cloud providers only; local Ollama is excluded from the Android MVP.
- No Termux/PRoot/Debian, PostgreSQL service, LAN listener or always-on daemon is required.
- Desktop runtime and cross-device synchronization remain separate, deferred product work.

## Merged implementation

- **Runtime and app data:** embedded Kotlin/Chaquopy runtime, FastAPI, SQLite, Projects, Tasks, Memory, Conversations, Chat/SSE, Activity and local Files.
- **Backup/restore:** encrypted full-app `.rhmbak` export/restore, with a schema validator that requires exactly one supported Alembic revision (PR #49).
- **Agent:** one fixed freshly confirmed read-only `project.context` Tool Gateway action (PR #26); PR #47 constrains the cloud prompt to the already-authorized context and starts provider I/O without an open SQLAlchemy transaction.
- **Chat and voice:** cancellable Chat/SSE and push-to-talk are merged in PR #40. PTT remains a speech-to-text cascade, not full-duplex Realtime/VAD/WebRTC.
- **Provider onboarding:** secure local credential flow and dynamic custom OpenAI-compatible profiles; PR #48 adds safe format hints without multi-vendor key probing.
- **Provider policy:** PR #50 tests that Android discovery/routing exposes cloud providers only, with no Ollama discovery or local-provider selection.
- **Release security:** PR #44 adds detached signed release metadata, strict manifest/package/version/platform/ABI/channel/hash checks, signer-lineage preflight and redirect-hop validation.
- **Python quality:** PR #51 adds Ruff 0.17.8 checks over Android-owned Python and F821/F823 checks for the pinned Core Android source slice.
- **SQLite migration testing:** PR #46 seeds and validates existing Memory, Conversation and ConversationMessage rows across both migration branches to the supported Android revision.

## CI baseline

Current main is `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`, including PR #60's backup/restore disclosure and native passphrase validation. Post-merge CI [#50530766094](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50530766094) passed Python, FastAPI/SQLite, release signing, Flutter tests/analysis, Kotlin tests and Android ARM64 Debug APK/package checks. The Debug artifact is ID `17327072555`; this does not constitute a production APK or release. Exact evidence is listed in [STATUS.md](STATUS.md).

## P0 — target-phone acceptance

- [ ] Cold start, runtime start/stop, app background/foreground, process death and recovery.
- [ ] Confirm loopback-only access and authenticated API behavior on the actual phone.
- [ ] Verify SQLite persistence, both migration paths, repeated initialization and interrupted-upgrade recovery.
- [ ] Verify Memory CRUD/search/provenance and cross-project isolation.
- [ ] Verify project/task CRUD, Activity filtering, pagination and audit redaction.
- [ ] Verify conversation history, SSE, idempotency, network interruption and cancellation races.
- [ ] Verify local Files: document picker, Arabic filenames, preview, deletion and low-storage behavior.
- [ ] Perform encrypted backup/restore on the same phone and a clean install; test wrong passphrase, tampering, interrupted restore and blob integrity.
- [ ] Verify Agent fresh confirmation, grant revocation, process recovery, project-only prompt and audit redaction.
- [ ] Verify Arabic RTL, English LTR, keyboard/insets, accessibility, permissions, memory and thermal behavior.

## P1 — live cloud provider acceptance

- [ ] Test Gemini, OpenAI and DeepSeek with credentials entered by the owner on the device.
- [ ] Verify one-destination validation, model discovery, selected model and provider-declared metadata.
- [ ] Exercise invalid/revoked key, 401/403, 429/quota, network loss, timeout, long response and SSE cancellation.
- [ ] Confirm no secret appears in logs, ordinary preferences, SQLite, API responses or backup archives.
- [ ] Confirm no unrequested cross-provider/model fallback or unexpected billable service switch.
- [ ] Preserve ambiguous-key behavior: generic/unknown prefixes require explicit provider choice; a key must never be broadcast to multiple vendors.

## P1 — voice acceptance

- [ ] Test PTT on the target Huawei/Android phone, including Arabic and Sudanese dialect, noise and language-pack availability.
- [ ] Test microphone permission denial/revocation and app foreground/background transitions.
- [ ] On the target Huawei/Android device, disconnect all networking and verify that the selected recognition service still returns transcripts with `onDevice: true`; repeat with the local-language pack removed to verify fail-closed behavior. Record Android API level, recognition engine, locale and result. Do not infer offline capability from locale listing or successful initialization alone.
- [ ] Keep full-duplex voice marked partial until a coordinated provider transport, VAD/turn-boundary logic and physical-device acceptance exist.

## Updater — Wi-Fi-only APK transfer guard (merged)

- PR [#59](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/59) is merged as `0e7c81de31e0c27b3053473fd0630258a638f76a`; exact-head CI [#50527603911](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50527603911) passed Python, FastAPI/SQLite, Flutter, Kotlin, Android ARM64 Debug APK and permission checks.
- The setting is opt-in and persisted. Android confirms the active network has Wi-Fi transport before requesting APK artifacts and rechecks during APK streaming. Unknown network state fails closed; the feature does not bind the entire process to Wi-Fi and bytes already in flight may still arrive after a network transition.
- Physical tests remain open: setting persistence, download on Wi-Fi, switching to mobile data mid-transfer, resuming after Wi-Fi returns and VPN behavior on Huawei/Android 10.

## AUD-023 — merged privacy disclosure; offline capability still unverified

- PR #57 is merged as `1f3a08d5c4bef4be5a049401b21f24ee750ddfac`; exact-head CI [#50522942459](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50522942459) passed.
- The UI describes Android on-device speech processing as a request only. The app does not bundle an offline model. Keep the Huawei/Android 10 no-network and missing-local-language tests open.

## P1 — transaction-lifetime investigation (Core implementation in Draft review)

- [x] Root cause isolated: ordinary Core ChatService previously retained database transactions and a conversation row lock across provider network I/O.
- [x] Core Draft PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66) implements expiring per-conversation leases; provider calls run without an open SQLAlchemy transaction, and final persistence is fenced by lease ID, request ID/hash and unexpired lease timestamp.
- [x] Legacy assistant messages with missing provider/model metadata are exposed as `unknown` in replay and API history; stored legacy rows are not rewritten and provider calls are not repeated.
- [x] Verified code/test head: `df4ada276f1bda70f287a29dda58932b043c81a7`. Exact-head CI [#50537911764](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50537911764) passed Ruff, migration 0008 on disposable PostgreSQL 16, and **396 tests in 14.85 seconds**.
- [x] Latest branch tip `c3602ebf58b47e80cfebd50b432397f53218c7c8` has documentation-only follow-up. Branch-tip CI [#50538089545](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50538089545) passed Ruff, disposable PostgreSQL 16 migration, and **396 tests in 12.22 seconds**.
- [ ] Complete independent review and approve/merge Core PR #66; it remains Draft/open and is not deployed.
- [ ] Prepare a separate Android vendor-sync only after Core review: Mobile migration history differs from Core history. Core `0008_conversation_turn_leases` must not be copied as-is; the Android chain is currently `0009_android_agent_action_authorizations` and needs its own SQLite revision after 0009.
- [ ] Update the Android-pinned conversation model/service, schema revision validator and backup/restore supported-revision checks together; verify clean creation, upgrade from an actual 0009 database, idempotent initialization, rollback safety and backup/restore compatibility.
- [ ] Run Mobile Python/SQLite, Flutter, Kotlin and ARM64 CI on the vendor-sync PR, then perform target-phone concurrency, interruption, backup/restore and provider-network acceptance. Do not mark Mobile AUD-015 resolved merely because Core CI passed.

Core Migration 0008 has only been applied to disposable CI PostgreSQL. No personal or production database has been migrated. Mobile Core pin remains `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f` until a separately reviewed vendor-sync change is accepted.

## P2 — production updater and release

- [x] Signed release manifest, package metadata checks, detached signature verification, signer-lineage preflight and per-hop redirect checks are merged in PR #44.
- [ ] Confirm the protected GitHub Actions secrets contain the original production signing identity and expected certificate.
- [ ] Verify the installed production package can be updated with the original signer on the target phone.
- [ ] Verify update-in-place preserves SQLite, local files, provider credentials and preferences.
- [ ] Test network loss/resume, process death, storage exhaustion, invalid manifest/signature and installer handoff.
- [ ] Publish a stable release only after the above acceptance gates pass.

## P2 — security and integrations

- [ ] Complete an independent review of updater manifest/signature and redirect trust boundaries.
- [x] Custom-provider DNS pinning and strict HTTPS validation are in main and covered by `test_provider_dns_pinning.py` (PR #22, exact merge CI [#50240995098](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50240995098)). Keep these tests as a permanent regression gate; do not generalize the allowlist to arbitrary outbound endpoints.
- [ ] Design any future MCP/remote integration separately with scoped credentials, allowlists, TLS/SSRF controls, revocation, audit and explicit user confirmation.
- [ ] Do not enable arbitrary HTTP, shell, file mutation or write-capable Agent tools.

## Deferred by decision

Desktop runtime, multi-device synchronization, Tailscale, PostgreSQL continuity, local inference/Ollama, inbound MCP, general AgentLoop and Android 24/7 server behavior are not part of this Android MVP. They require separate product approval, threat model and acceptance plan.


## AUD-011 — Projects and Tasks cursor pagination (merged 2026-12-19)

- PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) adds backwards-compatible authenticated cursor pages and Flutter load-more controls. Existing array routes remain unchanged.
- Exact candidate head: `388da2afe2204d55799e95cb86d294f213d231c6`.
- Exact-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) passed Python static analysis, FastAPI/Core SQLite, ARM64 Python wheel, Flutter tests, Flutter analysis, Kotlin tests, Android ARM64 Debug APK build, package identity/permission verification and artifact upload.
- The Arabic fixture issue was a test harness encoding defect: package:http's string `Response` encoded JSON fixtures as Latin-1; the fixtures now use UTF-8 bytes. No production API behavior was changed to mask the failed tests.
- PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) was squash-merged as `10bbcea2d4edd819c0bdedf789bb126281ec619c`. The capability is in main; merge-head CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) passed all jobs. Device pagination/refresh/filter acceptance remains open.


## AUD-015 — Android SQLite conversation lease candidate (2026-12-21)

- Core's transaction-boundary change is separate from the Android runtime. Mobile still pins Core `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f` and uses its own SQLite migration graph.
- Draft PR [#62](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/62) proposes revision `0010_android_conversation_turn_leases` after Android revision `0009_android_agent_action_authorizations`. It is not merged; main remains at the prior supported revision until review and approval.
- Candidate head `7692f5781aa40ef22bbc9518fb42ae64ab54d843` adds an explicit cancellation regression that proves lease cleanup, absence of partial persistence, and successful retry with the same request UUID.
- Exact-head CI [#50814214203](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50814214203) passed on `7692f5781aa40ef22bbc9518fb42ae64ab54d843`: Python/Ruff, FastAPI/SQLite integration, Flutter tests/analysis, Kotlin tests and Android ARM64 Debug APK build all succeeded. This is automated verification only; independent review and Huawei/Android 10 acceptance remain open.
- Required before merge: independent code review; complete exact-head CI; physical Huawei/Android 10 upgrade from a populated 0009 database; concurrent sends; stream cancellation/process interruption; Backup/Restore; and real cloud-provider traffic. Keep PR in Draft until those gates are satisfied.
