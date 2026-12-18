# RHM Mobile Server roadmap

**Review date:** 2026-12-18  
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

### Chat/SSE cancellation — PR #31 candidate

[PR #31](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/31) is based on current main. A thread-safe signal is propagated through FastAPI, AndroidCoreStore, ChatService and provider adapters. FastAPI polls client disconnect while provider I/O is active and closes the HTTPX response; cleanup is bounded. Flutter cancels the response subscription, stops TTS, restores the prompt and keeps the idempotency request ID. CI #1038 is in progress; Python/FastAPI/SQLite tests passed, while the ARM64 wheel/Flutter/Kotlin/APK stages remain pending.

### Push-to-talk — PR #35 candidate

[PR #35](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/35) is stacked on PR #31. It adds a microphone control using pinned `speech_to_text 7.3.0`, locale-aware interim transcription, explicit stop, optional on-device recognition without silent online fallback, manual transcript review before Send, and the existing Chat/SSE/TTS path. CI #1043 is in progress. It is a bounded push-to-talk cascade, not full-duplex Realtime, VAD, WebSocket or WebRTC.

### Update Manager signer hardening — PR #29 candidate

[PR #29](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/29) adds an independently signed release manifest, strict manifest/package/version/hash checks, installed signer-lineage preflight and fail-closed installer handoff. CI #1042 is in progress. It remains unmerged; production release acceptance and update-in-place testing are separate hard gates.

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

- [ ] Complete and merge PTT candidate PR #35 only after exact-head CI, code review and privacy checks pass.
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
- [ ] Complete PR #29 signed-manifest and signer-continuity candidate only after exact-head CI and security review pass.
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

 
## Verified continuation — 2026-12-18 (PR #40 merged, PR #42 in review)

PR [#40](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/40) is merged at `ca7f6049c927dabf63a4e0292d60f1c84a76d289`. Exact-head CI [#50371635955](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50371635955) passed. It integrates cancellable Chat/SSE requests and push-to-talk dictation. The PTT path uses pinned `speech_to_text 7.3.0`, interim transcription, manual transcript review, explicit stop and optional on-device recognition without silent online fallback. It is not full-duplex Realtime or VAD. Device tests for Arabic/Sudanese quality, offline languages, microphone permissions, lifecycle and interruption latency remain open.

The previous Chat cancellation candidate PR #31 is superseded by PR #40. The PTT integration was reconciled into PR #40; do not merge the older stacked candidates.

The signed Android updater is now under [PR #42](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/42), current head `f31fcbdfe7378691fbc4eed1e11c6c34cf517eb5`. It adds detached signed release-manifest validation, JKS/PKCS12 signing-tool tests, Android installed-signer lineage preflight, trusted redirect validation and cancellation of checksum/manifest requests. Exact-head CI [#50383981054](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50383981054) is in progress; it has passed Python/FastAPI/SQLite, canonical manifest generation and JKS/PKCS12 signer tests, while the Android wheel/Flutter/Kotlin/APK gates are pending. The older updater PR #29 is superseded. No production release is authorized until CI, signing-key continuity and physical update-in-place/data-preservation acceptance pass.

Main CI [#50373350839](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50373350839) passed on this main SHA and uploaded an ARM64 Debug APK artifact. Debug package ID remains `com.rhm.rhm_mobile.debug`; production package ID remains `com.rhm.rhm_mobile`.
