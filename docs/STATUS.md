# RHM Mobile Server — verified project status

**Verification date:** 2026-12-18  
**Main SHA:** `5133a06ae4967de435cd563ad5e3624d824f7f44`  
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
- PR #26: bounded Android read-only Agent execution using a fixed `project.context` tool, fresh confirmation, one-use authorization, project grant revalidation and recovery.

Main uses Flutter, Kotlin, Chaquopy CPython in-process, FastAPI on `127.0.0.1:8765`, app-private SQLite and file blobs. Inference is cloud-based. Termux/PRoot, PostgreSQL, LAN listeners, local Ollama, always-on server operation and automatic cross-device synchronization are not part of the Android MVP.

## Exact-head CI evidence

- Main CI #995 passed on the earlier baseline commit `2a2d80f`; it validates Python/FastAPI/SQLite, Flutter tests/analyze, Kotlin, ARM64 Debug packaging, package identity and artifact upload for that baseline.
- Agent PR #26's full CI #1000 passed on earlier candidate head `d381782`. PR #26 is now merged. The final PR head included a later SQLite grant-revocation regression test; run #1011 was still running at its last observed status. Do not extrapolate older CI to a different SHA.
- Chat Stop PR #32: [CI #1034](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50363821312), exact head `77058ed`: **passed all stages** including Python/FastAPI/SQLite, ARM64 wheel, Flutter unit/widget tests, Flutter analysis, Kotlin, Debug APK build, Debug package identity and artifact upload. Android device acceptance and code/security review remain open.
- Signed updater PR #29: [CI #1042](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50365449446), exact head `5555874`, is still running at the ARM64 `pydantic-core` wheel step; subsequent Flutter/Kotlin/APK stages are pending. Prior #1036 passed Flutter tests but failed analysis due to a duplicate direct `dart:typed_data` import, removed in this head.
- Push-to-talk PR #34: [CI #1039](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50364990638), exact head `67cba03`, passed Python/FastAPI/SQLite, ARM64 wheel, Flutter tests and Flutter analysis; Kotlin tests are in progress and APK/package identity remains pending. It depends on PR #32 and must be retargeted to main after the parent is accepted.

The uploaded CI artifacts are Debug APKs with package ID `com.rhm.rhm_mobile.debug`, not production updates.

## Provider Gateway

PR #24 is merged into main. The implementation separates provider and model registries, describes only the Android adapter's actual capabilities, records provider-declared model metadata without inferring capability from identifiers, uses the product priority Gemini → OpenAI → DeepSeek, and prevents cross-provider fallback unless both app policy and the request opt in.

Still required on the target phone: live Gemini, OpenAI and DeepSeek calls with user-owned credentials; invalid/expired keys; 401/403/429/quota; network loss; timeout; long responses; SSE cleanup; model discovery/selection; and confirmation that secrets never enter logs or backups. CI does not validate live credentials.

## Agent execution

Agent v1 is merged in PR #26. Its only executable action is one explicitly confirmed `project.context` read through the pinned Core Tool Gateway followed by one cloud summary. The implementation uses run-scoped one-use authorization, exact owner/project/agent/tool binding, SQLite writer-lock serialization with grant revalidation, one active run, CAS lifecycle, project-only provider context, timeout bounds and restart recovery.

It is not general AgentLoop, model-selected tools, MCP, shell, writes, multi-step scheduling, background execution or multi-agent automation. Device acceptance still required: fresh confirmation, revocation races, process death, low memory, project isolation, provider cancellation and persistent run UI.

## Chat cancellation — candidate PR #32

PR #32 is a focused rebase of the cancellable Chat Stop implementation onto current main after Agent v1 merged. It adds a Stop button, closes the Flutter HTTP response subscription, propagates a thread-safe cancellation token through FastAPI and Core to OpenAI-compatible/Ollama streaming adapters, interrupts an active HTTPX response read, stops queued TTS, removes uncommitted partial assistant content, restores the prompt and prevents late provider completion from persisting a stopped turn.

Cancellation during DNS/connect/request establishment is still bounded by HTTPX connection/write timeouts rather than guaranteed instantaneous. Exact-head CI #1034 passed; code/security review and physical Android/provider interruption-latency acceptance remain open.

## Voice — dependent candidate PR #34

PR #34 adds explicit push-to-talk dictation, locale matching, transcript draft handling, a 45-second per-session limit, local recognition selection when offline mode is enabled, lifecycle cancellation and voice diagnostics. It depends on PR #32.

This is not full duplex, continuous listening, Realtime API, VAD, background recording or always-on microphone access. Device acceptance remains required for Arabic/Sudanese transcription, offline model availability, microphone permission, noisy environments, interruptions and battery behavior.

## MCP

The embedded Android runtime has no Python MCP transport/server or remote GitHub MCP pilot. The More-tab runtime allowlist explicitly excludes `mcp`, and `more_tab_availability_test.dart` asserts that MCP remains unavailable on embedded Android while advanced server modules remain available in full-server mode. Flutter MCP API/UI artifacts in the repository do not prove an embedded Android backend exists. Do not expose the screen or invoke these endpoints from the Android runtime until the transport, scoped OAuth, TLS, revocation, owner/project authorization, untrusted-output handling and audit gates pass.

The approved next design after Agent acceptance is a read-only GitHub pilot through the pinned Core Tool Gateway, not inbound MCP or arbitrary tools.

## Signed updater — candidate PR #29

Main currently contains stable release discovery, foreground/WorkManager checks, streamed download, resume, checksum validation and installer handoff. PR #29 proposes:
- canonical JSON release manifest binding version, release tag, package ID, APK asset name, size and SHA-256;
- detached RSA/SHA-256 manifest signature produced using the same protected key alias as the production APK;
- verification with the public certificate embedded in the candidate APK;
- PackageManager package-ID and signing-lineage compatibility check against the installed app;
- fail-closed behavior before installer handoff.

PR #29 is not merged. Exact-head CI #1042 is running on `5555874`. No stable release with the new signed-manifest assets is verified as published.

## Backup / Files / Activity

Main's tests cover full SQLite+blob backup, restore journal recovery for old/new database states, wrong passphrase/tamper rejection, file-blob integrity and file upload/download/delete with content-signature and path checks. CI passing proves automated behavior only. Device acceptance remains required for clean-install restore, interrupted app process, low storage, Arabic filenames, large archives, wrong passphrase, tampering and recovery copy.

## Android device acceptance — not proven by CI

Still required on target hardware:

1. Cold start, runtime start/stop, process death, safe restart, low memory and battery/thermal behavior.
2. SQLite persistence/migrations across upgrades; Chat/history/SSE/Stop/retry; Memory CRUD/search and project-scope isolation.
3. Projects/Tasks, Activity filtering/pagination, authorization and audit redaction.
4. Local file upload/download/preview/delete, Arabic filenames, PDF preview and low-storage behavior.
5. Encrypted backup/restore on same and clean installation; wrong passphrase, tampering, process death, file-blob integrity and recovery copy.
6. Live providers, model catalog, quota/auth/network/timeout and no unexpected billable fallback.
7. Agent confirmation, project-only context, grant revocation, recovery and cancellation.
8. Push-to-talk permission, offline recognition, Arabic/Sudanese transcription, interruption and accessibility.
9. Signed update-in-place over a production install with matching package/signer; preserve SQLite, local files, secure provider credentials and preferences.

## Release state

- Main version: `0.1.14+15`.
- Production package: `com.rhm.rhm_mobile`; CI Debug package: `com.rhm.rhm_mobile.debug`.
- No stable production Release with verified APK, checksum and signed manifest assets is currently confirmed.
- Production release tagging is blocked until original signer continuity, protected workflow secrets, exact-head CI, phone acceptance and data-preserving update-in-place are proven. Never generate a replacement signing key just to make CI pass.

## Active development PRs

- PR #29: signed updater manifest and installed signer preflight; CI #1042.
- PR #32: Chat/SSE cancellation rebase on Agent v1; CI #1034.
- PR #34: push-to-talk dictation; dependent on PR #32; CI #1039.
- PR #28 and PR #30 are older branches and must not be merged directly.

## Deferred by product decision

Desktop runtime, multi-device synchronization, Tailscale, PostgreSQL continuity, local Ollama, inbound MCP, full duplex/Realt ime voice, always-on Android service, arbitrary shell/filesystem tools and guaranteed 24/7 operation require separate product approval, threat model and acceptance plan.

## Engineering guardrails

- Feature work starts from current main on a focused branch and is delivered as a reviewable PR.
- Require exact-head CI, code/security review and physical-device acceptance for Android behavior, provider credentials, storage and installation.
- No production merge, signing tag or release before explicit approval and the release gate.
- Never modify the separate Core repository or existing Termux/PostgreSQL environment as part of Android work.
- Keep API keys, bearer tokens, signing keys, passphrases and production data out of Git, CI logs/artifacts, backups and Notion.
