# RHM Mobile Server roadmap

**Review date:** 2026-12-18  
**Main SHA:** `5133a06ae4967de435cd563ad5e3624d824f7f44`  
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
- Narrow one-tool read-only Android Agent execution (PR #26; merged).

## Current implementation wave

### P0 — Chat cancellation (PR #32)

Rebased onto main after Agent v1 merged. Adds an accessible Stop action, cancellation from Flutter SSE to FastAPI/Core/provider response, TTS interruption, no partial-turn commit, prompt restoration and retry idempotency. Exact-head CI #1034 passed all Python, Flutter, Kotlin, Debug APK identity and artifact stages. Merge gate: code/security review and Android device acceptance.

### P1 — Voice push-to-talk (PR #34)

Dependent on PR #32. Adds explicit push-to-talk dictation, locale-aware recognition, transcript draft preservation, bounded 45-second recognition session, optional on-device recognition, lifecycle cancellation and diagnostics. Exact-head CI #1039 passed Python, Flutter tests and analysis; Kotlin tests are in progress, APK validation pending. This is not full duplex/Realtime/VAD/continuous listening. Merge after PR #32 is accepted and PR #34 is retargeted to main.

### P1 — Signed Update Manager (PR #29)

Adds canonical signed manifest metadata, detached RSA/SHA-256 signature generated with the production APK key, verification against the candidate APK's embedded certificate, installed package/signer-lineage preflight, fail-closed installer handoff and tests. Exact-head CI #1042 is in progress after fixing duplicate typed_data import. Do not merge or tag a release until exact-head validation and device update-in-place acceptance pass.

## P0 — phone-wide acceptance

- [ ] Runtime lifecycle, process death, persistence and migrations.
- [ ] Chat/history/SSE/Stop/retry and project-scope isolation.
- [ ] Memory CRUD/search/provenance/cross-project isolation.
- [ ] Projects/tasks, Activity filtering and audit redaction.
- [ ] Local Files with Arabic filenames, PDF preview, low storage and deletion.
- [ ] Full encrypted backup/restore including database and blobs, tamper/wrong-password/process-death recovery.
- [ ] Provider keys and real calls; Agent confirmation and cancellation.
- [ ] Push-to-talk permission, offline recognition, Arabic/Sudanese transcription and interruptions.
- [ ] Signed update over production install with package/signer continuity and data preservation.

## P1 — live Provider Gateway acceptance

- [ ] Test Gemini first, then OpenAI, then DeepSeek on Android using credentials entered locally.
- [ ] Verify model discovery, selected model and provider-declared metadata; unknown capabilities remain unavailable.
- [ ] Exercise invalid/expired keys, 401/403, 429/quota, network loss, timeout, long responses and SSE cleanup.
- [ ] Confirm no silent cross-provider/model fallback or unexpected billable switch.
- [ ] Verify provider secrets never appear in API responses, logs, SQLite exports or backups.
- [ ] Keep Responses API/native protocols behind separate explicit adapters; current Android adapter is Chat Completions + SSE only.

## P1 — MCP / Tool Gateway

- [ ] After Agent v1 acceptance, design a separate read-only GitHub pilot through the pinned Core Tool Gateway.
- [ ] Require strict tool allowlists, scoped OAuth credentials, TLS, token revocation, owner/project authorization, untrusted-output treatment and audit events.
- [ ] Require explicit confirmation for every side effect.
- [ ] Keep MCP hidden in the embedded Android runtime until transport and authorization are implemented. Existing Flutter API/UI artifacts do not prove a working Android MCP backend.
- [ ] No inbound MCP, write-capable tools, arbitrary HTTP, shell or filesystem mutation until threat model and device tests pass.

## P2 — Update Manager and release security

- [x] Stable release discovery, foreground checks, best-effort WorkManager checks, streamed download/resume, checksum validation and installer handoff are in main.
- [ ] Complete PR #29's signed manifest and installed signer-continuity preflight on exact-head CI.
- [ ] Confirm the original production signer/keystore and protected release secrets; never rotate/generate a replacement without a migration plan.
- [ ] Test manifest/signature/digest substitution rejection, Wi-Fi loss/resume, process death, storage exhaustion and installer approval.
- [ ] Test update-in-place preserving SQLite, local files, secure provider keys and preferences.
- [ ] Consider Stable/Beta channels and rollback only after signing and recovery are proven.

## Deferred by decision

Desktop runtime, multi-device synchronization, Tailscale, PostgreSQL continuity, local inference/Ollama, full duplex/Realtime voice, continuous listening, inbound MCP and Android 24/7 server behavior are separate future product decisions. They require explicit approval, threat model and acceptance plan; do not silently add them to the Android MVP.
