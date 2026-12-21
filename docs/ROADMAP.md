# RHM Mobile Server roadmap

**Review date:** 2026-12-19  
**Main SHA:** `0e7c81de31e0c27b3053473fd0630258a638f76a`  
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

Current main `0e7c81de31e0c27b3053473fd0630258a638f76a` includes merged PRs #53–#57 and PR #59's opt-in Wi-Fi-only APK download guard. PR #59 exact-head CI [#50527603911](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50527603911) passed both jobs. Post-merge main CI [#50528896689](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50528896689) is running (Python passed; ARM64 Python wheel build in progress). Exact-head evidence for merged hardening is listed in [STATUS.md](STATUS.md).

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

## P1 — transaction-lifetime investigation

- [ ] Review the ordinary pinned Core ChatService transaction/session scope across provider network I/O.
- [ ] Design a safe transaction boundary and preserve conversation ordering/idempotency under SQLite concurrency.
- [ ] Add regression tests for disconnect, timeout, concurrent sends, WAL/checkpoint behavior and process interruption before changing the pinned Core integration.
- [ ] Do not treat PR #47's Agent-specific boundary as a fix for ordinary ChatService.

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


## Android conversation lease vendor-sync — 2026-12-20

- Core PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66) is merged as `d62334eb992f46cc29179e989c9358b4921e244b`; Core main is `e205613b1538482fd0e49e833e14c190940b5b6`. Its lease implementation passed CI [#50538089545](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50538089545): Ruff, disposable PostgreSQL 16 migration and 396 tests.
- Android uses a separate Alembic graph. This candidate introduces Android migration `0010_android_conversation_turn_leases` after `0009_android_agent_action_authorizations`; Core migration 0008 is not copied into the Android chain.
- The Android ChatService now has an implementation candidate for expiring per-conversation leases using conditional SQLite UPDATE statements. Provider I/O is moved outside database transactions; streaming renews leases, checks cancellation and releases only its own lease on failure/disconnect. A stale worker cannot persist after lease replacement.
- Concurrent requests should return a conflict instead of waiting behind a process-local chat mutex. Deletion rejects an unexpired lease. Backup preflight checks the new revision and four lease columns.
- Added regressions cover upgrade from a populated 0009 database, duplicate request rejection, expired owner fencing, active deletion protection and backup-column validation. Exact-head CI and physical-device acceptance are still required before treating these changes as verified.
- No production database, user data, provider secret, signing key or release was modified.


## Backup compatibility — Android schema 0010 candidate (2026-12-21)

- Main currently remains on schema 0009 until Draft PR [#62](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/62) is approved and merged.
- The candidate accepts exactly 0009 (the previous release) and 0010 (the proposed current schema). 0010 backups require all lease columns; 0009 backups are validated under their prior contract and upgraded to 0010 on normal runtime initialization after restore.
- Unknown/older schemas, missing required tables, empty Alembic state and multi-head snapshots continue to be rejected.
- New end-to-end regression: `test_legacy_0009_application_backup_restores_and_migrates_to_0010`.
- Candidate head `59d1740f00462248ae600ed0941f1ef20f51217c`; CI [#50818563510](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50818563510) had passed Ruff and FastAPI/SQLite tests, with Android ARM64 work still running when this entry was prepared.
