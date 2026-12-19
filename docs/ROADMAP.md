# RHM Mobile Server roadmap

**Review date:** 2026-12-19  
**Main SHA:** `ca7f6049c927dabf63a4e0292d60f1c84a76d289`  
**App version:** `0.1.14+15`  
**Product scope:** standalone Android runtime, app-private SQLite, cloud AI inference.

## Product architecture

- Flutter owns UI/navigation.
- Kotlin owns Android lifecycle, secure native bridges, notifications, updater and platform integration.
- Chaquopy hosts CPython and the selected Core/FastAPI slice in the app process.
- FastAPI/Uvicorn binds to `127.0.0.1:8765` with a process-local bearer token.
- SQLite and file blobs are app-private.
- Cloud providers are used for inference; local Ollama is not part of the Android MVP.
- No Termux, PRoot, Debian, PostgreSQL, LAN exposure, boot receiver or 24/7 guarantee.
- Desktop runtime and cross-device synchronization remain optional, separate future work.

## Merged main capabilities

- Embedded runtime, FastAPI, SQLite and local lifecycle (PR #16).
- Secure provider onboarding and dynamic custom provider support (PR #17).
- Signed production release workflow (PR #18).
- App update discovery, settings, diagnostics and installer handoff (PR #19).
- Project context and audited task update routes (PR #21).
- Projects/tasks extended operations, Activity, local Files, encrypted Backup/Restore and Agent control plane (PR #22).
- Documentation/architecture synchronization (PR #23).
- Provider/model metadata contract, conservative adapter capability reporting, explicit no-silent-fallback behavior and timeout classification (PR #24).

Main CI #995 passed on exact SHA `2a2d80f`. This validates automated tests/building, not physical-device behavior.

## Current implementation state — Agent, Chat cancellation, voice and updater

### Agent v1 — merged

PR [#26](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/26) is merged into main. Its single allowed Android operation is a freshly confirmed `project.context` read-only call through the pinned Core Tool Gateway, followed by one cloud summary. It includes one-use authorization, project-grant/profile revalidation, one active run, CAS lifecycle, restart recovery and project-only provider context. Exact-head CI #1011 passed Python/FastAPI/SQLite, Android wheel build, Flutter tests/analyze, Kotlin, ARM64 Debug APK/package identity and artifact upload.

It is not a general AgentLoop, LLM-selected tools, multi-step scheduling, MCP, shell access, file mutation or write-capable automation. Physical-device authorization/revocation/provider/recovery testing remains open.

### Chat/SSE cancellation — merged in PR #40



### Push-to-talk — integrated in PR #40; voice remains partial

PR #40 includes a microphone control using pinned `speech_to_text 7.3.0`, locale-aware interim transcription, explicit stop, optional on-device recognition without silent online fallback, manual transcript review before Send, and the existing Chat/SSE/TTS path. This is a bounded push-to-talk cascade, not full-duplex Realtime, VAD, WebSocket or WebRTC. Arabic/Sudanese quality, offline language availability, microphone permission revocation and background/foreground behavior remain phone-acceptance items.

### Update Manager signer hardening — PR #44 candidate

[PR #44](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/44) is the clean replacement based directly on current main after PR #40. It binds the APK name, size, SHA-256, package ID, tag, version, platform, ABI, channel, minimum supported app version and declared dependencies; verifies the detached signature and installed signer lineage; tests JKS/PKCS12; validates HTTPS asset hosts on port 443; and makes checksum/manifest/APK downloads abortable. Current head `bcc11e7fdef64f29468e1a7e01858c8f01f13cbe`; exact-head CI [#50389672221](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50389672221) passed all automated CI jobs. Production update-in-place remains a separate hard gate.

PRs #25, #28, #30 and #33 are superseded/closed; do not merge those older branches.

## P0 — Agent v1 phone acceptance

- [x] Implement the bounded single-tool read-only runtime and integrate it with the pinned Core Tool Gateway.
- [x] Add fresh per-run confirmation, one-use authorization envelope, grant/profile revalidation, replay prevention, one-active-run admission, CAS lifecycle and restart recovery.
- [x] Validate that the only exposed operation is read-only `project.context`; arbitrary client-selected tools and write-capable actions are rejected.
- [x] Complete the exact PR #26 CI gate (#1011) for Python/FastAPI/SQLite, Flutter tests/analyze, Kotlin and ARM64 Debug APK/package identity.
- [ ] On the target phone, test real-provider run, owner/project grant revocation, permission change, process interruption, low-memory recovery and persisted result UI.
- [ ] Verify authorization audit redaction and provider request context isolation using real project data on-device.

## P1 — live Provider Gateway acceptance

- [ ] Test Gemini first, then OpenAI, then DeepSeek on Android using credentials entered locally by the user.
- [ ] Verify model discovery, selected model, provider-declared metadata and that unknown capabilities remain unavailable.
- [ ] Exercise invalid key, expired/revoked key, 429/quota, network loss, timeout, long responses and SSE cleanup.
- [ ] Confirm no silent cross-provider/model fallback or unexpected billable switch.
- [ ] Verify provider secrets never appear in API responses, logs, SQLite exports or backups.
- [ ] Keep Responses API/native protocols behind separate explicit adapters; current Android adapter is Chat Completions + SSE only.

## P1 — Voice


- [ ] Test PTT on the target Huawei/Android phone: Arabic and Sudanese dialect, language packs, noise, permission denial/revocation, background/foreground and interruption latency.
- [ ] Verify offline mode stays on-device and fails closed when the requested offline language/model is not available.
- [ ] Implement/validate a coordinated full-duplex transport only after the product selects a provider protocol.
- [ ] Add voice activity detection and turn-boundary state handling.
- [ ] Add provider-side session cancellation, reconnect/recovery, bounded audio buffers and resource limits.
- [ ] Keep full-duplex voice labelled partial until device acceptance passes; PTT is not a substitute for full duplex.

## P1 — MCP / Tool Gateway

- [ ] After Agent v1 passes physical-device acceptance, design Android MCP transport as a separate reviewed slice.
- [ ] Begin with a read-only GitHub pilot through the pinned Core Tool Gateway only.
- [ ] Require strict allowlists, scoped OAuth credentials, TLS, revocation, owner/project authorization, untrusted-output treatment and audit events.
- [ ] Require explicit confirmation for every side effect.
- [ ] Keep inbound MCP, write-capable tools, arbitrary HTTP, shell and file mutation hidden until the threat model and device tests pass.

## P2 — Update Manager and release security

- [x] Stable release discovery, foreground checks, best-effort WorkManager checks, resumable download, checksum validation and Android installer handoff are implemented.
- [ ] Complete PR #44 signed-manifest and signer-continuity candidate only after exact-head CI and security review pass.
- [ ] Verify production package ID and signer lineage against the original installed app on the target phone.
- [ ] Confirm protected release secrets and the persistent original keystore are available; never rotate/generate a replacement without an explicit migration plan.
- [ ] Test checksum rejection, Wi-Fi loss/resume, process death, storage exhaustion and installer approval.
- [ ] Test update-in-place and preservation of SQLite, local files, secure provider keys and preferences.
- [ ] Consider Stable/Beta channels and rollback only after the signing and recovery model is proven.

## P0 — phone-wide acceptance

- [ ] Runtime lifecycle, process death, persistence and migrations.
- [ ] Chat/history/SSE/retry and project-scope isolation.
- [ ] Memory CRUD/search/provenance/cross-project isolation.
- [ ] Projects/tasks, Activity filtering and audit redaction.
- [ ] Local Files with Arabic filenames, PDF viewer, low storage and deletion.
- [ ] Full encrypted backup/restore including database and blobs, tamper/wrong-password/process-death recovery.
- [ ] Provider keys and real calls; agent confirmation and cancellation.
- [ ] Arabic RTL, English LTR, keyboard/insets, touch targets, accessibility, battery/thermal/low-memory.
- [ ] Signed update over production install with identity/data continuity.

## Deferred by decision

Desktop runtime (F1–F6), optional device synchronization (G1–G9), Tailscale, PostgreSQL continuity, local inference/Ollama, inbound MCP and Android 24/7 server behavior are not part of this Android MVP. They require separate product approval, threat model and acceptance plan; do not silently add them to the mobile baseline.

 
## Verified continuation — 2026-12-18 (PR #40 merged, PR #44 in review)

PR [#40](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/40) is merged at `ca7f6049c927dabf63a4e0292d60f1c84a76d289`. Exact-head CI [#50371635955](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50371635955) passed. It integrates cancellable Chat/SSE requests and push-to-talk dictation. The PTT path uses pinned `speech_to_text 7.3.0`, interim transcription, manual transcript review, explicit stop and optional on-device recognition without silent online fallback. It is not full-duplex Realtime or VAD. Device tests for Arabic/Sudanese quality, offline languages, microphone permissions, lifecycle and interruption latency remain open.

The previous Chat cancellation candidate PR #31 is superseded by PR #40. The PTT integration was reconciled into PR #40; do not merge the older stacked candidates.

The signed Android updater is now under [PR #44](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/44), current head `bcc11e7fdef64f29468e1a7e01858c8f01f13cbe`, based directly on main. Exact-head CI [#50389672221](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50389672221) is in progress. The current candidate requires exact-head CI, code review, production signer continuity and physical update-in-place/data-preservation acceptance. Older PR #42 was closed as superseded after its branch was found to be behind/diverged from main. No production release is authorized yet.

Main CI [#50373350839](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50373350839) passed on this main SHA and uploaded an ARM64 Debug APK artifact. Debug package ID remains `com.rhm.rhm_mobile.debug`; production package ID remains `com.rhm.rhm_mobile`.


## Verification refresh — 2026-12-19

The signed updater candidate [PR #44](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/44) is at `bcc11e7fdef64f29468e1a7e01858c8f01f13cbe`. Its exact-head CI [#50389672221](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50389672221) passed all automated gates: FastAPI/SQLite, canonical manifest and JKS/PKCS12 signing tests, ARM64 Python wheel, Flutter tests and analysis, Kotlin tests, ARM64 Debug APK, package identity and artifact upload. The PR remains open for independent source/security review. Do not publish a production tag until the original signing identity and update-in-place preservation of SQLite, local files, secure credentials and preferences are verified on the target phone.


## Engineering hardening queue — 2026-12-19

- **PR #44 — updater redirect security:** [current head](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/44) `89f6be3f833555099e562099e81013d9f89d9efd`. Adds a nonstandard-port redirect rejection test in addition to per-hop HTTPS host validation. Exact-head CI [#50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772) is queued. No merge or release until exact-head CI, review and phone acceptance.
- **PR #45 — Python quality:** [current PR](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/45) `80ead3725f627f28456e433fda0457b918528437`. Ruff 0.17.8 checks Android-owned Python and F821/F823 checks the pinned Core Android slice without modifying it. Static job and host tests passed; exact-head CI [#50464565134](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464565134) is still running.
- **PR #46 — SQLite migration data preservation:** [current PR](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/46) `11f9561275b95fd05b48f3a048b5ca5e3dd44939`. Covers existing conversation/message/memory records through the sibling migration merge; host tests passed, full CI [#50464309777](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464309777) still running.
- **PR #47 — Agent context boundary:** [current PR](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/47) `b80311c4450e71c4b5398dd6aaa0da8c6160d783`. Removes duplicate project-context fetch, keeps global memory retrieval disabled and tests that no DB transaction is open at provider invocation; host tests passed, full CI [#50464850335](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464850335) still running.

Keep the Core source pin unchanged. These candidates do not authorize a stable release or replace physical-phone acceptance.


## Hardening candidates — exact-head CI snapshot (2026-12-19 08:36 UTC)

- PR #45 Python Ruff gate: all CI passed on exact head; PR open pending review.
- PR #47 Android Agent context/transaction boundary: all CI passed on exact head; PR open pending review. This is limited to Agent v1 and does not resolve ordinary ChatService transaction lifetime.
- PR #44 signed updater: Flutter, Kotlin and ARM64 wheel gates passed on latest head; APK/package verification remains in progress.
- PR #46 SQLite data preservation: both migration branch paths are seeded; host, wheel and Flutter gates passed; Kotlin/APK stages remain.
- PR #48 safe provider-key format hints: host tests passed; ARM64 and app gates remain.
- PR #49 backup validation: host tests passed; ARM64 and app gates remain. It rejects multi-head Alembic snapshots by requiring exactly one supported revision row.
- PR #43 documentation: current head queued for CI.

No candidate has been merged in this continuation. Physical-device and release gates remain mandatory.


## Engineering verification update — 2026-12-19 (PRs #44–#49)

- **PR #44 — signed updater:** head `89f6be3f833555099e562099e81013d9f89d9efd`; full exact-head CI passed in [run #50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772), including host tests, release-manifest/JKS/PKCS12 signing checks, Flutter, Kotlin, ARM64 Debug APK, package identity and artifact upload. The added test rejects a redirect to an allowlisted GitHub CDN on port 8443 before contacting it. PR remains open/unmerged.
- **PR #45 — Python static analysis:** head `80ead3725f627f28456e433fda0457b918528437`; full exact-head CI passed in [run #50464565134](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464565134), including the pinned Ruff 0.17.8 checks and all Android build/test gates. PR remains open/unmerged.
- **PR #46 — SQLite migration preservation:** head `899d0a903a5fa1141c64929186abec2c676a6cda`; full exact-head CI passed in [run #50465254396](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465254396). Tests seed pre-existing Memory, Conversation and ConversationMessage rows on both Alembic sibling branches and verify the rows/quality metadata survive the merge to revision `0009_android_agent_action_authorizations`. PR remains open/unmerged.
- **PR #47 — Agent prompt and transaction boundary:** head `b80311c4450e71c4b5398dd6aaa0da8c6160d783`; full exact-head CI passed in [run #50464850335](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464850335). The provider prompt uses only the approved Tool Gateway project context, excludes extra global-memory search, and tests that no SQLAlchemy transaction is open when the provider request starts. PR remains open/unmerged.
- **PR #48 — safe API-key hints:** head `cc15b7e5fb9fb5e2003d92b5566440c2c5c6318f`; pure local format classification recognizes Gemini-like `AIza` and OpenAI project-key `sk-proj-` hints, while generic/unknown/case-mismatched keys remain ambiguous and require explicit provider selection. Exact-head CI [run #50465580412](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465580412) has passed the Python integration, ARM64 wheel, Flutter tests/analyze and Kotlin tests; ARM64 APK/package/artifact gates remain in progress. PR remains open/unmerged.
- **PR #49 — SQLite backup revision integrity:** latest head `a227bfd00796e7ffea23565ca6f0d45296b3d1e7` now requires exactly one supported Alembic revision in a backup snapshot. Its test also calls the public restore entry point with a multi-revision snapshot and asserts the live database remains integral and retains one revision after rejection. Exact-head CI [run #50466431376](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50466431376) is running; the earlier run on the prior head was superseded and cancelled. PR remains open/unmerged.

All results above are CI evidence only. No physical-device, live-key, encrypted backup/restore drill, or production update-in-place acceptance is claimed.
