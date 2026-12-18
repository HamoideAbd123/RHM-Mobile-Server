# RHM Mobile Server roadmap

**Review date:** 2026-12-18  
**Main SHA:** `2a2d80ffe9f4b33f8bef092e21898288d3a32cf6`  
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

## Current implementation wave — Agent execution

PR [#26](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/26) rebases the bounded read-only Agent runtime on top of PR #24's merged Provider Gateway. It uses one fixed `project.context` read-only tool, a fresh per-run user confirmation, a single-use action authorization, project-grant revalidation, one active run, restart recovery and a bounded cloud summary.

PR #26 is not merged. Exact-head CI #996 is in progress at last verification. Code review and real-device acceptance are required before merge. The earlier pre-rebase PR #25 must not be merged.

This slice is deliberately not general AgentLoop, MCP, LLM-selected tool execution, multi-step scheduling, shell access, file mutation or write-capable automation.

## P0 — candidate acceptance

- [ ] Finish PR #26 exact-head Python/FastAPI/SQLite, Flutter, analysis, Kotlin and ARM64 APK/package identity CI.
- [ ] Review authorization envelope, atomic single-use consumption, project-grant revalidation, project-only context, timeout and cancellation/recovery logic.
- [ ] Test execution on the target phone with a real provider, revocation, process interruption, low memory and persistent run UI.
- [ ] Confirm that the only exposed operation is read-only `project.context`; no arbitrary tools are accepted.

## P1 — live Provider Gateway acceptance

- [ ] Test Gemini first, then OpenAI, then DeepSeek on Android using credentials entered locally by the user.
- [ ] Verify model discovery, selected model, provider-declared metadata and that unknown capabilities remain unavailable.
- [ ] Exercise invalid key, expired/revoked key, 429/quota, network loss, timeout, long responses and SSE cleanup.
- [ ] Confirm no silent cross-provider/model fallback or unexpected billable switch.
- [ ] Verify provider secrets never appear in API responses, logs, SQLite exports or backups.
- [ ] Keep Responses API/native protocols behind separate explicit adapters; current Android adapter is Chat Completions + SSE only.

## P1 — Voice

- [ ] Implement/validate a coordinated full-duplex transport only after a provider protocol is selected.
- [ ] Add voice activity detection and turn-boundary state handling.
- [ ] Make cancellation abort the upstream provider stream, not merely suppress late UI output.
- [ ] Add reconnect/recovery, bounded buffers and resource limits.
- [ ] Test Arabic/Sudanese speech, interruptions, noisy environments, microphone permissions and accessibility on the target phone.
- [ ] Keep the feature labelled partial until those gates pass.

## P1 — MCP / Tool Gateway

- [ ] After PR #26 is accepted, design Android MCP transport as a separate reviewed slice.
- [ ] Begin with a read-only GitHub pilot through the pinned Core Tool Gateway only.
- [ ] Require strict allowlists, scoped OAuth credentials, TLS, revocation, owner/project authorization, untrusted-output treatment and audit events.
- [ ] Require explicit confirmation for every side effect.
- [ ] Keep inbound MCP, write-capable tools, arbitrary HTTP, shell and file mutation hidden until the threat model and device tests pass.

## P2 — Update Manager and release security

- [x] Stable release discovery, foreground checks, best-effort WorkManager checks, resumable download, checksum validation and Android installer handoff are implemented.
- [ ] Add an independently authenticated signed release manifest (a checksum sidecar from the same release host is not publisher authentication).
- [ ] Verify production package ID and signer fingerprint against the original installed app.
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
