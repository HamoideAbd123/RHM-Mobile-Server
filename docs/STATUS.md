# RHM Mobile Server — verified project status

**Verification date:** 2026-12-20  
**Verified main SHA:** `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`  
**Application version:** `0.1.14+15`  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

This is the current status snapshot. Main is `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`; PR #60 is merged after PRs #53–#57 and #59. Post-merge exact-head CI [#50530766094](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50530766094) passed both jobs, including Python static analysis, FastAPI/SQLite integration, signed release tooling, Flutter tests and analysis, Kotlin tests, ARM64 Debug APK build and package identity verification. The Debug APK artifact is ID `17327072555` (`com.rhm.rhm_mobile.debug`); it is not a production build. Application version remains `0.1.14+15`, and no production tag or release was created. Historical snapshots below must not override this current state.

## Current architecture

RHM Mobile is a standalone Android application with Flutter UI, Kotlin lifecycle/platform integration, in-process Chaquopy CPython, embedded FastAPI bound to `127.0.0.1:8765`, app-private SQLite and local file blobs. AI inference uses cloud providers only. The Android target does not require Termux/PRoot/Debian, PostgreSQL, a LAN listener, local Ollama or a guaranteed 24/7 background daemon. The separate RHM Core repository and its source pin are unchanged.

## Merged implementation and hardening

| Area | Verified state in main |
|---|---|
| Embedded runtime and local API | Kotlin/Chaquopy host, loopback FastAPI, process-local authentication and app-private SQLite are integrated. |
| Core app features | Projects, Tasks, Memory, Conversations, Chat/SSE, Activity, local Files and encrypted full-app Backup/Restore are integrated. |
| Chat cancellation and voice | PR #40 merged Chat/SSE disconnect cancellation and push-to-talk. PTT is not full-duplex voice. |
| Agent v1 | PR #26 provides one freshly confirmed, fixed read-only `project.context` action. PR #47 ensures the provider receives only the approved Tool Gateway context and that no SQLAlchemy transaction is open at provider submission. |
| SQLite migration safety | PR #46 adds seeded data-preservation coverage for both Alembic migration paths through `0009_android_agent_action_authorizations`; PR #53 makes runtime diagnostics require exactly that supported revision. |
| Backup schema validation | PR #49 requires exactly one supported Alembic revision row; empty, unsupported and multi-head snapshots are rejected. |
| Provider onboarding | PR #48 adds narrow local key-format hints; ambiguous keys require explicit provider selection and one destination validation request. |
| Custom provider transport | PR #22 validates all DNS answers and pins discovery/chat/streaming to a selected public IP while preserving Host/SNI and disabling redirects/proxies. Regression tests are in `test_provider_dns_pinning.py`. |
| Cloud-only provider policy | PR #50 protects the Android cloud-only discovery/routing boundary; local Ollama is not registered. |
| Signed updater | PR #44 adds a signed release manifest, strict package/platform/ABI/channel/version/hash checks, signer-lineage preflight and per-hop redirect validation. |
| Python quality gate | PR #51 adds pinned Ruff 0.17.8 checks for Android-owned Python and undefined-name checks for the pinned Core Android source slice. |

## CI evidence

- **Current main after PR #60:** exact SHA `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`; post-merge CI [#50530766094](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50530766094) passed both jobs, including Flutter, Kotlin, Python, FastAPI/SQLite, release-signing checks and Android ARM64 Debug APK/package identity verification. Artifact ID: `17327072555` (Debug only).
- **Speech privacy disclosure:** PR #57 merged as `1f3a08d5c4bef4be5a049401b21f24ee750ddfac`; exact-head CI [#50522942459](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50522942459) passed. AUD-023 device acceptance remains open.
- **PR #53 / runtime revision gate:** exact-head CI [#50475737608](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50475737608) passed both jobs and PR #53 was merged as main commit `ab9d08ed6a590eea252c38457e35dcba2017e0e9`.
- **Current main:** CI [#50478690740](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50478690740) passed Python static analysis and Flutter/Android ARM64 Debug packaging on exact main SHA `ab9d08ed6a590eea252c38457e35dcba2017e0e9`.
- **Updater:** PR #44 exact-head CI [#50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772) passed.
- **Migration preservation:** PR #46 exact-head CI [#50465254396](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465254396) passed.
- **Agent context boundary:** PR #47 exact-head CI [#50464850335](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464850335) passed.
- **Key-format hints:** PR #48 exact-head CI [#50465580412](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465580412) passed.
- **Cloud-only provider routing:** PR #50 exact-head CI [#50466730747](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50466730747) passed.
- **Python static analysis:** PR #51 exact-head CI [#50468359976](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50468359976) passed.

CI success proves the reported automated checks only. It does not prove live provider credentials, physical-device behavior, production signer continuity or update-in-place data preservation.

## Remaining acceptance gates

The following are not certified by CI and remain required on the target Android phone:

1. Runtime cold start, start/stop, process death, restart, low-memory and battery/thermal behavior.
2. Real Gemini, OpenAI and DeepSeek calls using owner-supplied credentials; model discovery, invalid/revoked keys, quota/rate limits, network loss, timeouts and cancellation.
3. Chat/SSE disconnect behavior and PTT usability, including Arabic/Sudanese recognition, offline language availability, microphone permissions and lifecycle interruptions.
4. Memory, project/task, Activity and conversation scope/isolation behavior with real data.
5. Local file upload/download/preview/delete, Arabic filenames, low storage and recovery behavior.
6. Encrypted backup/restore on the same and a clean installation, including wrong passphrase, tampering, interrupted operations and file-blob integrity.
7. Agent confirmation, grant revocation, provider execution, process recovery and persisted UI behavior.
8. Production update-in-place with the original installed package/signing identity, preserving SQLite, file blobs, secure provider credentials and preferences.

## Voice privacy disclosure — AUD-023 (merged; device acceptance open)

- PR #57 is merged as `1f3a08d5c4bef4be5a049401b21f24ee750ddfac`; exact-head CI [#50522942459](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50522942459) passed both jobs.
- The Android speech-recognition setting now describes local processing as a request, not a guarantee. Chat and Voice Diagnostics do not infer offline execution from the `onDevice` flag, locale availability or successful service initialization.
- No offline model or language pack is bundled. AUD-023 remains open until the Huawei/Android 10 test runs with Wi-Fi and mobile data disabled and missing-local-language behavior is verified.

## Release state

- Production package: `com.rhm.rhm_mobile`; CI Debug package: `com.rhm.rhm_mobile.debug`. A Debug APK must not be installed as an update to Production.
- PR #44 signed-manifest and signer-lineage code is merged. This is not proof that a stable production release has been published or that the target phone can update in place.
- Do not create a production release tag until the original protected signing identity is confirmed and the physical update-in-place test passes. Never generate or rotate the production signing key as a workaround.
- Android's package installer still requires user approval; silent installation is not supported.

## Open review queue

Immediately after PR #60, no Mobile pull requests were open. This documentation reconciliation is now proposed as Draft PR [#61](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/61); it is not merged. PR [#60](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/60) is merged as `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`; it documents that restore replaces the SQLite database and local file tree, that post-backup RHM changes are not retained, and that secure provider API keys are excluded and remain unchanged. Native passphrase validation is centralized at 12–1,024 characters. The Wi-Fi-only updater's real-device Wi-Fi/cellular/VPN acceptance remains open.

## Deferred by product decision

Desktop runtime, multi-device synchronization, Tailscale, PostgreSQL continuity, local inference/Ollama, inbound MCP, general AgentLoop/write-capable tools and guaranteed 24/7 Android server operation remain separate product decisions. They must not be silently added to the Android MVP.

## Engineering guardrails

- Start new work from current `main` and keep each change reviewable.
- Require exact-head CI and security review; require physical-device acceptance for Android lifecycle, provider, data, signing and installation behavior.
- Keep the Core source pin unchanged unless a separate reviewed migration decision authorizes a change.
- Keep API keys, bearer tokens, signing keys, passphrases and production data out of Git, CI logs/artifacts, backups and Notion.
- Never report a device, live-provider or production-release acceptance step as complete without observed evidence.

## SQLite runtime revision reporting — PR #53 merged (2026-12-19)

- PR [#53](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/53) merged to main as `ab9d08ed6a590eea252c38457e35dcba2017e0e9`.
- Exact-head CI [#50475737608](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50475737608) passed both workflow jobs.
- Runtime status now requires exactly one supported `alembic_version` row: `0009_android_agent_action_authorizations`; empty, unsupported and multi-head states fail closed. The migration target, runtime status and backup validator share `ANDROID_SCHEMA_REVISION`.
- Regression coverage exercises empty, unsupported single, multiple and recovery-to-supported states. No migration, production data or pinned Core source changed.

AUD-015 is being addressed in separate Core Draft PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66). Current Core PR branch tip is `c3602ebf58b47e80cfebd50b432397f53218c7c8` (documentation-only follow-up after verified code/test head `df4ada276f1bda70f287a29dda58932b043c81a7`). Latest branch-tip CI [#50538089545](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50538089545) passed Ruff, migration 0008 on disposable PostgreSQL 16, and **396 tests in 12.22 seconds**; exact code/test-head CI [#50537911764](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50537911764) also passed **396 tests in 14.85 seconds**. The Core fix adds expiring per-conversation leases, expiry-checked compare-and-set persistence, disconnect/error cleanup, and explicit `unknown` provenance for legacy assistant messages. PR #66 remains Draft/open and is not merged or deployed.

Mobile integration is still blocked on a separate migration/vendor-sync review. Mobile stays pinned to Core `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`; its SQLite chain is `0009_android_agent_action_authorizations`. Core migration `0008_conversation_turn_leases` descends from Core `0007_device_pairing_sessions`, whereas Android's `0008_android_readonly_agent_runtime` and `0009_android_agent_action_authorizations` are different revisions. Do not copy Core migration 0008 into the Android tree or change the pin directly. The future vendor-sync must add an Android-specific migration after 0009, update the vendored conversation model/service, and validate upgrades from clean install and real 0009 data plus backup/restore.

## AUD-011 — Project and task cursor pagination (merged to main)

- Main now exposes authenticated `GET /projects/page` and `GET /tasks/page` (including `/api/v1` aliases) with stable keyset cursors; the legacy `GET /projects` and `GET /tasks` array endpoints remain backwards-compatible.
- PR #54 was reviewed against stable `(created_at, id)` keyset ordering, strict bounded cursors, filter/refresh race handling and the unchanged legacy array contract. Flutter screens now include typed page DTOs and explicit load-more controls.
- Regression coverage forces tied creation timestamps to exercise the UUID tie-breaker and checks no duplicate/lost rows across multiple pages; Flutter tests cover page parsing, query parameters and load-more UI.
- PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) merged as `10bbcea2d4edd819c0bdedf789bb126281ec619c`. Candidate-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) and merge-head main CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) both passed all jobs, including Android ARM64 Debug APK package identity and requested-permission checks.


## Reconciliation — Android conversation leases and cancellation regression (2026-12-21)

- **Verified Mobile main remains:** `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`; post-merge CI [#50530766094](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50530766094) passed both jobs. The Android lease vendor-sync is not in main.
- **Candidate:** [PR #62](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/62) remains Draft/open against main. Its current head is `7692f5781aa40ef22bbc9518fb42ae64ab54d843`. The branch adds Android-specific migration `0010_android_conversation_turn_leases` after `0009_android_agent_action_authorizations`; it does not import Core migration 0008 or change the pinned Core source.
- **New cancellation regression:** `test_cancelled_stream_releases_turn_lease_and_allows_same_request_retry` cancels after a partial stream delta, verifies all lease fields are cleared and no partial messages are persisted, then retries with the same request UUID and verifies one complete user/assistant turn.
- **Exact-head validation:** PR CI [#50814214203](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50814214203) completed successfully on `7692f5781aa40ef22bbc9518fb42ae64ab54d843`; both jobs passed, including Python/Ruff, FastAPI/SQLite lease and cancellation regressions, Flutter tests/analysis, Kotlin tests, Android ARM64 Debug APK build, package identity checks and artifact upload. Debug APK artifact ID `17442904919` (89,086,446 bytes); it is a test artifact, not a production release.
- **Review/device boundary:** PR #62 has no recorded independent review yet and remains Draft. The real 0009-device upgrade, concurrent sends, process interruption, SSE disconnect on the phone, Backup/Restore and live-provider checks remain unverified. Do not merge or call AUD-015 complete before these gates.
