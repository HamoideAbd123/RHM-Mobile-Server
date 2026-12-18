# RHM Mobile Server — verified project status

**Verification date:** 2026-12-18  
**Main SHA:** `ca7f6049c927dabf63a4e0292d60f1c84a76d289`  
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

- Main CI [#995](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50259241220), exact main commit `2a2d80f`, passed the baseline Python/FastAPI/SQLite, Flutter, analysis, Kotlin and ARM64 Debug APK gates.
- Agent v1 PR #26 exact-head CI [#1011](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50358439891) passed Python/FastAPI/SQLite, Android pydantic-core wheel, Flutter tests/analyze, Kotlin tests, ARM64 Debug APK, package ID and artifact upload before PR #26 was merged.
- The latest main SHA `5133a06` includes PR #26 and the docs traceability merge. The CI artifact remains a Debug package (`com.rhm.rhm_mobile.debug`), not a production update.

## Provider Gateway

PR #24 is merged into main. The implementation now separates provider and model registries, describes only the Android adapter's actual capabilities, records provider-declared model metadata without inferring capability from identifiers, uses the product priority Gemini → OpenAI → DeepSeek, and prevents cross-provider fallback unless both app policy and the request opt in.

Still required: live Gemini, OpenAI and DeepSeek acceptance on the phone with user-owned credentials; quota/auth/network/timeout cases; confirmation that secrets never enter logs/backups; and model discovery/selection behavior for real accounts. CI does not validate live credentials.

## Agent runtime v1 — merged baseline

- PR #26 is merged into main. Its fixed execution path is one freshly confirmed `project.context` read through the pinned Core Tool Gateway followed by one cloud summary.
- It includes one-use run authorization, project/profile/grant revalidation, CAS lifecycle, one-active-run admission, restart recovery, project-only provider context and bounded provider timeout.
- Exact-head CI #1011 passed Python/FastAPI/SQLite, Android wheel build, Flutter tests/analyze, Kotlin tests, ARM64 Debug APK/package identity and artifact upload.
- It is not a general AgentLoop: no LLM-selected tools, multiple tools/steps, multi-agent scheduling, MCP, shell, file writes or external side effects.
- Agent cancellation while the provider request is in flight remains cooperative and bounded; the Chat/SSE client cancellation work is separately implemented in PR #31 and not yet merged.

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
- A SHA-256 sidecar from the same GitHub Release is not independent publisher authentication. PR #29 is the unmerged candidate adding a detached signed release manifest and installed signer-lineage preflight; exact-head CI and physical-device update-in-place remain open.
- Production release tagging is blocked until physical-device acceptance, original signer/keystore continuity and update-in-place data preservation are documented. Never generate a replacement signing key merely to make CI pass.

## Active development PRs

- [PR #31 — cancellable Chat/SSE](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/31), head `12f1d3dc53a74eb1d471159b1edad911624a8e73`, is based on current main `5133a06`. It closes the active HTTPX provider response on client disconnect and bounds the SSE cleanup wait. CI #1038 is running; host Python/FastAPI/SQLite passed at last observation, wheel/Flutter/Kotlin/APK gates are still pending.
- [PR #35 — push-to-talk voice](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/35), head `831763b603069a8716455a392a77ecc49e9ddb00`, is stacked on PR #31. CI #1043 is running after a previous cancelled attempt. It is PTT, not full-duplex Realtime.
- [PR #29 — signed update manifest and signer continuity](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/29), head `5555874c2bfd93793fe2d90d84ed2a65acd4fd3e`. CI #1042 is running. It is not merged; no stable production release is authorized until physical signer continuity/update-in-place passes.
- PRs #25, #28, #30 and #33 are superseded and closed; use PRs #31, #35 and #29 respectively.

## Deferred by product decision

Desktop runtime, multi-device synchronization, Tailscale, Postgres continuity, local Ollama, full-server notifications/device administration, inbound MCP, and guaranteed 24/7 Android server operation are separate future product decisions, not hidden blockers for the standalone Android MVP.

## Engineering guardrails

- Feature work starts from current main on a focused branch and is delivered as a reviewable PR.
- Require exact-head CI, code/security review and physical-device acceptance for Android-specific behavior.
- Never modify the separate Core repository or the user's existing Termux/PostgreSQL environment as part of Android work.
- Keep API keys, bearer tokens, signing keys, passphrases and production data out of Git, CI logs/artifacts, backups and Notion.

 
## Verified status correction — 2026-12-18 (main `ca7f6049c927dabf63a4e0292d60f1c84a76d289`)

PR #40 is merged into main. Its exact-head CI #50371635955 passed, and main CI #50373350839 passed on the current main SHA. Chat/SSE cancellation and push-to-talk are now part of main; physical Android testing is still required for cancellation latency, Arabic/Sudanese recognition, offline recognition, permissions and lifecycle interruptions.

PR #42 is the only active development PR. It adds signed release metadata and installed signer-lineage verification. Current head is `f31fcbdfe7378691fbc4eed1e11c6c34cf517eb5`; exact-head CI #50383981054 is running. The host Python/FastAPI/SQLite tests, canonical manifest test and JKS/PKCS12 signing tests passed in that run. Android wheel, Flutter, Kotlin, ARM64 APK and artifact gates are not yet confirmed.

The older Chat candidate PR #31 and updater candidate PR #29 are superseded/closed. PR #35's PTT work is integrated into the PR #40 release line. No stable production release or data-preserving update-in-place test is claimed.

The current Android baseline is ``ca7f6049c927dabf63a4e0292d60f1c84a76d289``, app version `0.1.14+15`. Debug APKs use `com.rhm.rhm_mobile.debug`; production installs use `com.rhm.rhm_mobile`. Do not use a Debug APK to update Production.
