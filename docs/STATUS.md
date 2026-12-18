# RHM Mobile Server — verified project status

**Verification date:** 2026-12-18  
**Main SHA:** `2a2d80ffe9f4b33f8bef092e21898288d3a32cf6`  
**Application version:** `0.1.14+15`  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

## Current verified baseline

Main contains:

- PR #16: embedded Android runtime foundation (Kotlin/Chaquopy, loopback FastAPI, SQLite).
- PR #17: dynamic cloud-provider onboarding, secure credential bridge and custom OpenAI-compatible providers.
- PR #18: signed production release workflow.
- PR #19: app-update discovery/settings/diagnostics and installer handoff.
- PR #21: project context and audited Task PATCH/API parity.
- PR #22: project rename/archive/restore, task deletion, Activity, local Files, encrypted full-app backup/restore and Agent profile/grant/plan/approval control plane.
- PR #23: documentation synchronization.
- PR #24: conservative Provider/Model capability registry, provider-declared metadata, no inferred capabilities and explicit fallback policy.

The Android app uses Flutter for UI, Kotlin for lifecycle/platform integration, Chaquopy for CPython in-process, FastAPI on `127.0.0.1:8765`, app-private SQLite and local file blobs. Inference is cloud-based. Termux/PRoot, PostgreSQL, LAN listeners, local Ollama, always-on background server and automatic cross-device synchronization are not part of the Android MVP.

## CI evidence

- Main CI [#995](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50259241220), exact main commit `2a2d80f`: passed host Python/FastAPI/SQLite tests, ARM64 Python wheel build, Flutter unit/widget tests, Flutter analysis, Kotlin runtime tests, Android ARM64 Debug APK build, package identity validation and artifact upload.
- The uploaded main artifact is `rhm-mobile-android-arm64-debug` (artifact ID `17211130055`). It is a Debug package, not a production update.
- PR #26 candidate CI [#996](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50352896817), head `3423dbda1e70b5990d11dc894c490c14f3b19af6`: in progress at last observation. Do not call it green until all jobs complete successfully on this exact SHA.

## Provider Gateway

PR #24 is merged into main. The implementation now separates provider and model registries, describes only the Android adapter's actual capabilities, records provider-declared model metadata without inferring capability from identifiers, uses the product priority Gemini → OpenAI → DeepSeek, and prevents cross-provider fallback unless both app policy and the request opt in.

Still required: live Gemini, OpenAI and DeepSeek acceptance on the phone with user-owned credentials; quota/auth/network/timeout cases; confirmation that secrets never enter logs/backups; and model discovery/selection behavior for real accounts. CI does not validate live credentials.

## Agent runtime candidate

- Superseded PR #25 was based on a pre-PR24 history and could not merge cleanly with current main.
- PR #26 is the reconciled candidate: [read-only Agent runtime over current main](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/26).
- Its only executable action is one explicitly confirmed `project.context` read through the pinned Core Tool Gateway, followed by one cloud summary. It includes run-scoped one-use authorization, project-grant revalidation, bounded provider timeout, CAS lifecycle transitions, restart recovery and project-only context.
- The candidate is not merged. Exact-head CI, authorization/privacy code review and Android device testing remain required.
- General AgentLoop, LLM-selected tools, multiple tools/steps, multi-agent scheduling, MCP, shell, file writes and external side effects remain unsupported.
- Cancellation is cooperative during an in-flight provider request: the request is bounded and a late result is discarded, but the transport is not forcibly aborted immediately.

## Android device acceptance — not proven by CI

Still required on the target Android device:

1. Cold start, runtime start/stop, process death, safe restart, low-memory and battery/thermal behavior.
2. SQLite persistence and migrations across upgrade; chat/history/SSE, Memory CRUD/search and project-scope isolation.
3. Project/task mutation, Activity filtering/pagination and audit redaction.
4. Local file upload/download/preview/delete, Arabic filenames and low-storage behavior.
5. Encrypted backup/restore on the same and clean installation; wrong passphrase, tampering, process interruption, file-blob integrity and recovery copy.
6. Live provider calls, quota/auth/network failures, model catalog and selected-provider correctness.
7. Agent run confirmation, project-only context, grant revocation, process recovery and cancellation.
8. Arabic RTL, English LTR, keyboard/insets, accessibility and permission flows.
9. Production update-in-place with the existing package ID and verified signer; preserve SQLite, files, secure credentials and preferences.

## Release state

- Main declares `0.1.14+15`.
- Production package: `com.rhm.rhm_mobile`; CI Debug package: `com.rhm.rhm_mobile.debug`.
- The latest-release endpoint did not return a stable Release; no production APK/checksum pair is verified as published.
- A SHA-256 sidecar from the same GitHub Release is not independent publisher authentication. Signed release-manifest metadata remains a future hardening item.
- Production release tagging is blocked until physical-device acceptance, original signer/keystore continuity and update-in-place data preservation are documented. Never generate a replacement signing key merely to make CI pass.

## Active development PRs

- PR #26: reconciled single-tool read-only Agent execution candidate. See exact-head CI #996 and the security/device acceptance gates above.
- PR #25: earlier candidate branch, not based on the latest Provider Gateway main. Do not merge it; PR #26 is the reconciled replacement.

## Deferred by product decision

Desktop runtime, multi-device synchronization, Tailscale, Postgres continuity, local Ollama, full-server notifications/device administration, inbound MCP, and guaranteed 24/7 Android server operation are separate future product decisions, not hidden blockers for the standalone Android MVP.

## Engineering guardrails

- Feature work starts from current main on a focused branch and is delivered as a reviewable PR.
- Require exact-head CI, code/security review and physical-device acceptance for Android-specific behavior.
- Never modify the separate Core repository or the user's existing Termux/PostgreSQL environment as part of Android work.
- Keep API keys, bearer tokens, signing keys, passphrases and production data out of Git, CI logs/artifacts, backups and Notion.
