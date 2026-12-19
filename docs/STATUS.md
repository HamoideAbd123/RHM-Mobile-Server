# RHM Mobile Server — verified project status

**Verification date:** 2026-12-19  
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
- The current main SHA `ca7f6049c927dabf63a4e0292d60f1c84a76d289` includes PR #26 Agent v1 and PR #40 Chat/SSE cancellation plus push-to-talk. The CI artifact remains a Debug package (`com.rhm.rhm_mobile.debug`), not a production update.

## Provider Gateway

PR #24 is merged into main. The implementation now separates provider and model registries, describes only the Android adapter's actual capabilities, records provider-declared model metadata without inferring capability from identifiers, uses the product priority Gemini → OpenAI → DeepSeek, and prevents cross-provider fallback unless both app policy and the request opt in.

Still required: live Gemini, OpenAI and DeepSeek acceptance on the phone with user-owned credentials; quota/auth/network/timeout cases; confirmation that secrets never enter logs/backups; and model discovery/selection behavior for real accounts. CI does not validate live credentials.

## Agent runtime v1 — merged baseline

- PR #26 is merged into main. Its fixed execution path is one freshly confirmed `project.context` read through the pinned Core Tool Gateway followed by one cloud summary.
- It includes one-use run authorization, project/profile/grant revalidation, CAS lifecycle, one-active-run admission, restart recovery, project-only provider context and bounded provider timeout.
- Exact-head CI #1011 passed Python/FastAPI/SQLite, Android wheel build, Flutter tests/analyze, Kotlin tests, ARM64 Debug APK/package identity and artifact upload.
- It is not a general AgentLoop: no LLM-selected tools, multiple tools/steps, multi-agent scheduling, MCP, shell, file writes or external side effects.
- Agent-run cancellation while a provider request is in flight remains cooperative and bounded. Chat/SSE disconnect cancellation and push-to-talk are integrated in PR #40; real-device interruption latency and lifecycle behavior remain unverified.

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
- A SHA-256 sidecar from the same GitHub Release is not independent publisher authentication. PR #44 is the current unmerged candidate adding a detached signed release manifest, strict platform/ABI/channel/minimum-version checks, JKS/PKCS12 signing-tool tests and installed signer-lineage preflight. Exact-head CI [#50389672221](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50389672221) passed every automated job on the current head; independent source/security review and physical-device update-in-place remain open.
- Production release tagging is blocked until physical-device acceptance, original signer/keystore continuity and update-in-place data preservation are documented. Never generate a replacement signing key merely to make CI pass.

## Active development PRs

- [PR #40 — cancellable Chat/SSE and push-to-talk](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/40) is merged into main at `ca7f6049c927dabf63a4e0292d60f1c84a76d289`; exact-head CI #50371635955 passed.
- [PR #44 — signed release manifest and signer continuity](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/44), current head `bcc11e7fdef64f29468e1a7e01858c8f01f13cbe`, is open and unmerged. Exact-head CI [#50389672221](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50389672221) passed all automated CI jobs on the current head; independent source/security review and phone acceptance remain open. PR #42 was closed as superseded because its branch had diverged from main.

## Deferred by product decision

Desktop runtime, multi-device synchronization, Tailscale, Postgres continuity, local Ollama, full-server notifications/device administration, inbound MCP, and guaranteed 24/7 Android server operation are separate future product decisions, not hidden blockers for the standalone Android MVP.

## Engineering guardrails

- Feature work starts from current main on a focused branch and is delivered as a reviewable PR.
- Require exact-head CI, code/security review and physical-device acceptance for Android-specific behavior.
- Never modify the separate Core repository or the user's existing Termux/PostgreSQL environment as part of Android work.
- Keep API keys, bearer tokens, signing keys, passphrases and production data out of Git, CI logs/artifacts, backups and Notion.

 
## Verified status correction — 2026-12-18 (main `ca7f6049c927dabf63a4e0292d60f1c84a76d289`)

PR #40 is merged into main. Its exact-head CI #50371635955 passed, and main CI #50373350839 passed on the current main SHA. Chat/SSE cancellation and push-to-talk are now part of main; physical Android testing is still required for cancellation latency, Arabic/Sudanese recognition, offline recognition, permissions and lifecycle interruptions.

PR #44 is the active signed-updater candidate. It is based directly on current main, carries platform/ABI/channel/minimum-version metadata and installed signer-lineage verification. Exact-head CI #50389672221 is running on `bcc11e7fdef64f29468e1a7e01858c8f01f13cbe`; host Python/FastAPI/SQLite and manifest/signer tests are being checked. Android wheel, Flutter, Kotlin, ARM64 APK and artifact gates must all pass before merge.

The older Chat candidate PR #31 and updater candidates PR #29 and #42 are superseded/closed. PR #35's PTT work is integrated into PR #40; PR #44 is the active updater review. No stable production release or data-preserving update-in-place test is claimed.

The current Android baseline is ``ca7f6049c927dabf63a4e0292d60f1c84a76d289``, app version `0.1.14+15`. Debug APKs use `com.rhm.rhm_mobile.debug`; production installs use `com.rhm.rhm_mobile`. Do not use a Debug APK to update Production.


## Verification refresh — 2026-12-19

- Main remains `ca7f6049c927dabf63a4e0292d60f1c84a76d289`; main CI run [#50373350839](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50373350839) passed on that exact commit.
- PR [#44](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/44) current head `bcc11e7fdef64f29468e1a7e01858c8f01f13cbe` passed every CI job in exact-head run [#50389672221](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50389672221), including host FastAPI/SQLite tests, JKS/PKCS12 signing, Flutter tests/analyze, Kotlin tests, ARM64 Debug APK and package checks. It remains open and unmerged pending independent review and target-phone acceptance.
- A green CI run is not proof of production signer continuity or an update installed over the existing production app. No stable production APK release is claimed.


## Engineering hardening continuation — 2026-12-19

The current review queue extends beyond the original signed-updater checkpoint:

- PR [#44](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/44), head `89f6be3f833555099e562099e81013d9f89d9efd`, adds a regression test proving that an allowlisted GitHub CDN hostname on port 8443 is rejected before contact. Its exact-head run [#50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772) is queued. Earlier runs on intermediate heads were cancelled after subsequent pushes; do not treat them as final-head green.
- PR [#45](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/45), head `80ead3725f627f28456e433fda0457b918528437`, adds pinned Ruff 0.17.8 checks for Android-owned Python and undefined-name checks (F821/F823) in the pinned Core Android slice without editing Core. The static job passed and the host integration suite passed; full ARM64/Flutter/Kotlin/APK CI run [#50464565134](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464565134) is still running.
- PR [#46](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/46), head `11f9561275b95fd05b48f3a048b5ca5e3dd44939`, seeds an existing conversation, message and memory before the Conversations/Memory merge migration, then verifies all rows survive to revision `0009_android_agent_action_authorizations`. Host FastAPI/SQLite passed in run [#50464309777](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464309777); Android wheel and later gates remain in progress.
- PR [#47](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/47), head `b80311c4450e71c4b5398dd6aaa0da8c6160d783`, removes duplicate project-context compilation from the Agent provider path, keeps relevant-memory search disabled, and asserts no SQLite transaction remains open when provider execution begins. Host FastAPI/SQLite passed in run [#50464850335](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464850335); ARM64 wheel and later gates remain in progress.
- PR [#43](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/43) is documentation-only and its exact head `da2b7a954d8f2c86db5cf43f6d1291620d6421a3` passed full CI in run [#50463610230](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50463610230). It remains open/unmerged.

All five PRs remain open/unmerged. Host-test success, a passing quality job, or an earlier CI head does not substitute for full CI on the exact latest commit or the outstanding physical-device, live-provider, backup/restore and production update-in-place gates.


## Current hardening CI snapshot — 2026-12-19 08:36 UTC

- PR #45 Python quality gate: exact head `80ead3725f627f28456e433fda0457b918528437` passed all jobs in [#50464565134](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464565134), including Ruff 0.17.8, pinned-Core F821/F823, FastAPI/SQLite, Flutter, Kotlin, ARM64 Debug APK and artifact upload.
- PR #47 Agent context boundary: exact head `b80311c4450e71c4b5398dd6aaa0da8c6160d783` passed all jobs in [#50464850335](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464850335), including no-open-transaction provider boundary assertion, ARM64 package and APK upload.
- PR #44 updater: exact head `89f6be3f833555099e562099e81013d9f89d9efd` passed host, manifest/signer, ARM64 wheel, Flutter and Kotlin gates and is building/verifying the ARM64 Debug APK in [#50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772). Do not call it fully green until artifact/package verification completes.
- PR #46 migration data preservation: latest head `899d0a903a5fa1141c64929186abec2c676a6cda` includes seeded rows on both Alembic branches; host tests, ARM64 wheel and Flutter tests/analyze passed, with Kotlin tests running in [#50465254396](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465254396).
- PR #48 provider key hints: host FastAPI/SQLite and release-manifest tests passed; ARM64 wheel is running in [#50465580412](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465580412).
- PR #49 backup validator: host FastAPI/SQLite tests passed, ARM64 wheel is running in [#50465807934](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465807934).
- PR #43 documentation: current head `17848b93e68bd0a303f3d24dc6817a99adf0ce58` has queued CI [#50466006223](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50466006223).

All listed PRs remain open/unmerged. Host-test pass and partial CI progress must not be reported as full acceptance. Target-phone, live-provider, encrypted backup/restore and production update-in-place gates remain outstanding.


## Engineering verification update — 2026-12-19 (PRs #44–#49)

- **PR #44 — signed updater:** head `89f6be3f833555099e562099e81013d9f89d9efd`; full exact-head CI passed in [run #50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772), including host tests, release-manifest/JKS/PKCS12 signing checks, Flutter, Kotlin, ARM64 Debug APK, package identity and artifact upload. The added test rejects a redirect to an allowlisted GitHub CDN on port 8443 before contacting it. PR remains open/unmerged.
- **PR #45 — Python static analysis:** head `80ead3725f627f28456e433fda0457b918528437`; full exact-head CI passed in [run #50464565134](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464565134), including the pinned Ruff 0.17.8 checks and all Android build/test gates. PR remains open/unmerged.
- **PR #46 — SQLite migration preservation:** head `899d0a903a5fa1141c64929186abec2c676a6cda`; full exact-head CI passed in [run #50465254396](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465254396). Tests seed pre-existing Memory, Conversation and ConversationMessage rows on both Alembic sibling branches and verify the rows/quality metadata survive the merge to revision `0009_android_agent_action_authorizations`. PR remains open/unmerged.
- **PR #47 — Agent prompt and transaction boundary:** head `b80311c4450e71c4b5398dd6aaa0da8c6160d783`; full exact-head CI passed in [run #50464850335](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464850335). The provider prompt uses only the approved Tool Gateway project context, excludes extra global-memory search, and tests that no SQLAlchemy transaction is open when the provider request starts. PR remains open/unmerged.
- **PR #48 — safe API-key hints:** head `cc15b7e5fb9fb5e2003d92b5566440c2c5c6318f`; pure local format classification recognizes Gemini-like `AIza` and OpenAI project-key `sk-proj-` hints, while generic/unknown/case-mismatched keys remain ambiguous and require explicit provider selection. Exact-head CI [run #50465580412](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465580412) has passed the Python integration, ARM64 wheel, Flutter tests/analyze and Kotlin tests; ARM64 APK/package/artifact gates remain in progress. PR remains open/unmerged.
- **PR #49 — SQLite backup revision integrity:** latest head `a227bfd00796e7ffea23565ca6f0d45296b3d1e7` now requires exactly one supported Alembic revision in a backup snapshot. Its test also calls the public restore entry point with a multi-revision snapshot and asserts the live database remains integral and retains one revision after rejection. Exact-head CI [run #50466431376](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50466431376) is running; the earlier run on the prior head was superseded and cancelled. PR remains open/unmerged.

All results above are CI evidence only. No physical-device, live-key, encrypted backup/restore drill, or production update-in-place acceptance is claimed.
