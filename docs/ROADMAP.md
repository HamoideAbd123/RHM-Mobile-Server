# RHM Mobile Server roadmap

**Review date:** 2026-12-18  
**Main baseline:** `e2f1779a1af562e5e8f5dd7f4888f2d04e002095` (PR #22)  
**Application version on main:** `0.1.14+15`  
**Product decision:** standalone Android runtime, app-private SQLite, cloud AI providers.

## Product architecture and scope

- Flutter owns the application UI and navigation.
- Kotlin owns Android lifecycle, secure native bridges, notifications, update scheduling and platform integrations.
- Chaquopy hosts the selected Python Core/FastAPI services inside the application process.
- FastAPI/Uvicorn listens only on `127.0.0.1:8765` and uses a process-local bearer token.
- SQLAlchemy persists to app-private SQLite; local files are stored under app-private storage.
- Cloud AI providers are used for inference. Local Ollama, Termux/PRoot, PostgreSQL, laptop dependencies, LAN exposure and always-on/24×7 guarantees are outside the Android MVP.
- Cross-device synchronization is deferred and optional.

Older roadmap material describing Termux-managed Debian/PostgreSQL, boot-started server supervision or a laptop-first deployment is historical only. It is not an implementation instruction for the standalone Android app.

## Merged implementation on main

- [x] Embedded Kotlin/Chaquopy runtime, loopback FastAPI and SQLite foundation (PR #16).
- [x] Built-in and dynamic cloud-provider onboarding, secure credential bridge and custom OpenAI-compatible providers (PR #17).
- [x] Signed Android production-release workflow (PR #18).
- [x] App update settings, release discovery, checksum verification and installer handoff (PR #19 and updater implementation).
- [x] Project context and audited Task PATCH parity (PR #21).
- [x] Project rename/archive/restore and conversation-scope propagation; confirmed task deletion; authenticated Activity feed; app-private Files; encrypted full-app backup/restore; Agent profiles/grants/plans/approval records and validated DAG persistence; custom-provider DNS/IP pinning and proxy/redirect hardening (PR #22).

The merged app includes Conversations/Chat/SSE, Memory, Projects/Tasks, provider onboarding, Activity, Files, encrypted Backup/Restore and the Agent control plane. A planned Agent run or an approval record does not itself mean an operation is executing.

## Active review branches

| PR | Scope | Current state | Acceptance boundary |
|---|---|---|---|
| [#23](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/23) | Synchronize roadmap and engineering documentation | Open documentation PR | Keep architecture, version, release and CI claims aligned with main |
| [#24](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/24) | Provider model metadata and adapter-capability registry | Open; exact-head CI previously passed | Real provider acceptance still requires user-supplied credentials and phone testing |
| [#25](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/25) | One confirmed, bounded, read-only Agent project-context execution slice | Draft/open; exact-head CI pending | CI, authorization/privacy review, then physical-device acceptance |

PR #25 is limited to one fixed `project.context` read-only operation followed by one cloud completion. It is not general Core AgentLoop, MCP transport, multi-agent scheduling, arbitrary tool execution or write-capable automation.

## Next implementation priorities

### P0 — exact-head validation and device acceptance

- [ ] Finish PR #25 CI on its latest commit: Python/FastAPI/SQLite, Flutter tests, Flutter analysis, Kotlin tests, Android ARM64 packaging and package-identity checks.
- [ ] Review Agent run admission, one-use action authorization, project grant revalidation, provider timeout and project-only cloud context.
- [ ] On the target Huawei Android 10 device, test cold start, stop/restart, process death, SQLite persistence, real provider requests, cancellation and run-state recovery.
- [ ] Exercise Files and encrypted Backup/Restore on the phone, including Arabic filenames, low storage, wrong passphrase, tampering and restore recovery.
- [ ] Verify a production signed update only after the original package identity and signing certificate are confirmed.

### P1 — Provider Gateway

- [ ] Complete Provider Gateway P0–P4 from Notion: adapter contract, provider-declared model metadata, secure credential UX, quota/error behavior and explicit fallback policy.
- [ ] Test Gemini first, then OpenAI, then DeepSeek with credentials entered locally on the phone.
- [ ] Keep Responses API and other non-Chat-Completions protocols behind separate explicit adapters.
- [ ] Never infer capabilities from model names or silently switch to another billable provider.

### P1 — voice and cancellation

- [ ] Complete full-duplex transport, VAD, provider-side cancellation, reconnect/recovery and bounded resource use.
- [ ] Test Arabic/Sudanese speech quality and interruption behavior on the target device.
- [ ] Do not label a response as cancellable while its provider connection cannot be stopped.

### P1 — MCP and Tool Gateway

- [ ] Design Android MCP transport only after the fixed read-only Agent execution slice is accepted.
- [ ] Begin with an isolated read-only GitHub pilot through the pinned Core Tool Gateway.
- [ ] Require allowlists, scoped credentials/OAuth where applicable, owner/project authorization, explicit side-effect confirmation and audit events.
- [ ] Keep MCP and external write tools hidden until security and device gates pass.

### P2 — Update Manager and release security

- [ ] Verify the existing production package ID and signing-certificate fingerprint against a trusted installed production APK.
- [ ] Keep the signing key in a protected private workflow; never generate a replacement just to make CI pass.
- [ ] Add independently authenticated release-manifest metadata/signature before treating a same-source SHA-256 sidecar as publisher authentication.
- [ ] Complete device tests for Wi-Fi loss/resume, checksum rejection, installer approval, update-in-place and data preservation.
- [ ] Consider stable/beta channels and rollback only after release signing and recovery behavior are proven.

## App update behavior currently implemented

- [x] Stable release discovery from the fixed GitHub Releases endpoint, independent of the local FastAPI server.
- [x] Foreground checks on app launch and resume interval.
- [x] Best-effort WorkManager check every 12 hours when network is connected; Android may defer it.
- [x] Exact release/tag/asset URL validation, APK size bounds, streamed download, progress, cancellation and HTTP Range resume.
- [x] APK ZIP-header and SHA-256 verification before handing the file to Android's package installer.
- [x] User-controlled automatic-check preference; disabling it stops automatic foreground/background checks while manual checks remain available.
- [ ] Verify production signing continuity and update-in-place data preservation on the physical device.
- [ ] Add independently authenticated release-manifest verification.

The updater is separate from server-runtime update operations. It does not need the local API URL, local bearer token or AI-provider API key to discover an app release.

## Physical-device acceptance checklist

- [ ] Cold start, embedded runtime start/stop and safe restart after Android kills the process.
- [ ] Conversation history, project context, streamed chat, retry and provider/network failure behavior.
- [ ] Project rename/archive/restore, task edit/delete, Memory CRUD/search and cross-project isolation.
- [ ] Activity filtering/pagination and audit redaction.
- [ ] File upload/download/preview/delete, Arabic filenames and low-storage behavior.
- [ ] Encrypted backup/restore on the same and a clean installation; wrong passphrase, tampering, process death and file-blob consistency.
- [ ] Agent profile/grant/plan persistence, explicit run confirmation, project-only context and no unauthorized external action.
- [ ] Live Gemini/OpenAI/DeepSeek requests, quotas, timeouts and network errors.
- [ ] Signed update over the previous production install with SQLite, file blobs and secure-stored provider keys preserved.
- [ ] Arabic RTL, English LTR, keyboard/insets, screen reader, touch targets, voice permissions, low memory and thermal behavior.

## Release and merge guardrails

- No direct unreviewed changes to `main`; feature work goes through reviewable PRs.
- No changes to the separate Core repository or the user's existing Termux/PostgreSQL environment as part of Android work.
- No API keys, passphrases, private keys, signing secrets or production data in code, fixtures, logs or CI artifacts.
- CI success is required on the exact latest commit but does not replace physical-device acceptance.
- No stable release tag until production signing identity, update-in-place behavior and backup/restore recovery have been verified.
