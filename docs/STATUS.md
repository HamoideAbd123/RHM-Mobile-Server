# RHM Mobile Server — verified project status

**Status date:** 2026-12-18  
**Main baseline:** `e2f1779a1af562e5e8f5dd7f4888f2d04e002095`  
**Merged implementation:** PR #22, merge commit `e2f1779a1af562e5e8f5dd7f4888f2d04e002095`  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`  
**Application version in main:** `0.1.14+15`

## Merged in main

- PR #16: embedded Android runtime feasibility and Core/SQLite foundation.
- PR #17: dynamic cloud-provider onboarding, secure credential bridge, custom OpenAI-compatible providers and provider lifecycle management.
- PR #18: signed Android production release workflow.
- PR #19: app-update settings, diagnostics and download verification.
- PR #21: project-context retrieval and audited Task PATCH/API parity.
- PR #22: project rename/archive/restore and conversation-scope propagation; task deletion; authenticated Activity feed; app-private local Files; encrypted full-app backup/restore; Agent profiles, grants, planned runs, approval records and validated multi-agent DAG plans; custom-provider DNS/IP pinning and proxy/redirect hardening.

The merged baseline contains Flutter, Kotlin/Chaquopy, loopback FastAPI/Uvicorn, app-private SQLite, Conversations/Chat/SSE, Memory, Projects/Tasks, dynamic cloud-provider onboarding, Activity, Files, encrypted Backup/Restore, and the Agent control plane.

## Architecture and product boundary

- Flutter is the Android UI.
- Kotlin owns Android lifecycle, secure native bridges and platform integrations.
- Chaquopy hosts the selected Python Core/FastAPI services in the app process.
- FastAPI binds only to `127.0.0.1:8765` and requires the process-local bearer token for application routes.
- SQLite and file blobs are app-private. PostgreSQL and the separate Core repository are not modified by this mobile integration.
- Cloud inference is used; local Ollama inference is not part of the Android MVP.
- No Termux, PRoot, Debian userland, boot receiver, always-on daemon or laptop connection is required for normal app operation.
- Multi-device synchronization is deferred and optional.

## CI evidence

- PR-head CI run [#926](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50231685343) completed successfully on `5f57f635e336f493db119be6c6086f111574d0e3`. It passed Python/FastAPI/SQLite tests, Flutter tests and analysis, Kotlin runtime/backup tests, Android ARM64 debug packaging, package identity checks and artifact upload.
- Post-merge CI run [#928](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50240995098) completed successfully on the exact main merge commit `e2f1779a1af562e5e8f5dd7f4888f2d04e002095`, including all the same build and test stages.
- Green CI proves the automated pipeline and debug packaging passed. It does not replace real-device acceptance or establish that a stable production APK was published.

## Remaining embedded-runtime gaps

- **Physical-device acceptance:** cold start/stop, process death, persistence, project/task/memory/chat flows, files, backup/restore, provider calls, permissions, low-memory and update-in-place still require testing on the target Android phone.
- **Provider Gateway:** dynamic onboarding and provider routing are merged. PR #24 adds bounded provider-declared model metadata and an explicit Android adapter contract; its exact-head CI run #958 passed, but the PR remains open and live Gemini → OpenAI → DeepSeek acceptance is still required.
- **Agent execution:** main contains durable profiles/grants/plans/approval records. Draft PR #25 adds one confirmed `project.context` read-only run with single-use authorization, grant revalidation, startup recovery and bounded cloud completion. It is not merged; general AgentLoop/MCP/write tools and immediate HTTP cancellation remain out of scope.
- **MCP:** embedded Android MCP transport/registry, resources/prompts, Tool Gateway integration, OAuth identity/scopes and tool invocation are not implemented.
- **Voice:** STT/TTS, local audio library and chat SSE are partial. Full-duplex transport, VAD, provider-side cancellation, reconnect/recovery and Arabic/Sudanese evaluation remain incomplete.
- **Update Manager:** release discovery, foreground/background WorkManager checks, progress-aware resumable downloads, checksum validation and installer handoff exist. Independent release-manifest authentication, signed release channels, rollback and physical update-in-place acceptance remain incomplete.
- Cross-device synchronization, laptop runtime, device administration, full-server notifications and local inference remain deferred by the Android standalone MVP decision.

## Release state

- The Android signed production release workflow and in-app update UI are merged.
- `mobile/pubspec.yaml` currently declares `0.1.14+15`.
- The GitHub latest-release endpoint returned 404 at the latest verification. No stable APK/checksum release is currently verified as published.
- Do not push a stable release tag until physical-device acceptance, production signing identity continuity, update-in-place data preservation and backup/restore recovery tests have passed.
- Android package installation/update continues through Android's installer and user approval; silent installation is not promised.

## Active pull-request verification

- PR #23: documentation synchronization; current branch is being updated to remove stale Termux/PostgreSQL guidance and align release/update instructions.
- PR #24: provider model capability registry; exact-head CI run [#958](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50248321028) passed the then-current head `b5badd257fd8139d201d5fd210311aa1a2c5119a`; the PR remains open.
- PR #25: bounded read-only Agent execution; current head `591a8ca7d6157fd5f105db70560e16ee2e0e0138`; exact-head CI run [#963](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50258271791) is in progress. An earlier head failed a Flutter result-text finder; the test was scoped to its result dialog. The latest candidate also disables unscoped global-memory retrieval in Agent completions and adds a regression test proving project-only context.

The current Agent PR must not be marked ready or merged until exact-head CI and security review pass. No CI result proves physical-device behavior.

## Device acceptance checklist

Still required on the user's phone:
- Cold start, embedded server start/stop, Android process death and safe restart.
- Conversation history, streamed chat, retries, project context and project/task mutations.
- Memory CRUD/search, provenance and cross-project isolation.
- Activity filters, pagination and redaction.
- Local file upload/download/preview/delete, Arabic filenames and low-storage behavior.
- Full encrypted backup and restore on the same and a clean second installation; wrong-passphrase, tamper, process-death and storage-boundary cases.
- Agent plan/approval persistence and confirmation that no external action runs without execution-time authorization.
- Real Gemini/OpenAI/DeepSeek requests, quotas, network failures and custom-provider pinned transport.
- Signed update over the previous production install with SQLite, file blobs and provider credentials preserved.
- Arabic RTL, English LTR, voice permissions, accessibility, low-memory and resource behavior.

## Execution guardrails

- All new work starts from the latest `main` on a feature branch and goes through a reviewable PR.
- Do not modify the separate Core repository or the user's existing Termux/PostgreSQL environment as part of Android work.
- Do not merge unreviewed changes directly to `main`.
- No secrets, API keys, passphrases, private keys or production data in code, fixtures, GitHub artifacts or logs.
- Keep Agent execution and MCP hidden/disabled until authorization, transport and audit requirements pass.
- A feature is complete only with code, tests, CI evidence and device acceptance where applicable.
