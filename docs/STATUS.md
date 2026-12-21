# RHM Mobile Server — verified project status

**Verification date:** 2026-12-19  
**Verified main SHA:** `0e7c81de31e0c27b3053473fd0630258a638f76a`  
**Application version:** `0.1.14+15`  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

This is the current status snapshot. Main is `0e7c81de31e0c27b3053473fd0630258a638f76a`; PRs #53–#57 and Wi-Fi-only updater PR #59 are merged. PR #57 exact-head CI [#50522942459](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50522942459) and PR #59 exact-head CI [#50527603911](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50527603911) passed both jobs. Main post-merge CI [#50528896689](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50528896689) is running on this exact SHA: Python static analysis passed and the Flutter/Android ARM64 job is building the Android Python wheel. Historical snapshots below must not override this current state.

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

- **Current main after PRs #53–#57 and PR #59:** CI [#50528896689](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50528896689) is in progress on exact SHA `0e7c81de31e0c27b3053473fd0630258a638f76a`; Python static analysis passed, and the Flutter/Android job is building the ARM64 Python wheel.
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

Active review queue: backup/restore disclosure and native passphrase-boundary changes are being carried onto current main in a replacement pull request; the original PR #58 branch is superseded because it conflicted after PR #57/PR #59 merges and will not be force-merged. PR [#59](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/59) is merged as `0e7c81de31e0c27b3053473fd0630258a638f76a`; it adds the opt-in Wi-Fi-only APK guard and has passing exact-head CI [#50527603911](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50527603911). Real-device Wi-Fi-to-cellular/VPN testing remains open.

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

AUD-015 Core transaction-lifetime remediation is merged in Core PR #66 (`d62334e`) and passed 396 Core tests in CI #50538089545. Android still needed a separate SQLite vendor-sync because Android does not share the Core PostgreSQL migration graph; the candidate on branch `fix/android-chat-turn-leases-2026-12-20` adds Android revision 0010 and is pending exact-head CI and device acceptance.

## AUD-011 — Project and task cursor pagination (merged to main)

- Main now exposes authenticated `GET /projects/page` and `GET /tasks/page` (including `/api/v1` aliases) with stable keyset cursors; the legacy `GET /projects` and `GET /tasks` array endpoints remain backwards-compatible.
- PR #54 was reviewed against stable `(created_at, id)` keyset ordering, strict bounded cursors, filter/refresh race handling and the unchanged legacy array contract. Flutter screens now include typed page DTOs and explicit load-more controls.
- Regression coverage forces tied creation timestamps to exercise the UUID tie-breaker and checks no duplicate/lost rows across multiple pages; Flutter tests cover page parsing, query parameters and load-more UI.
- PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) merged as `10bbcea2d4edd819c0bdedf789bb126281ec619c`. Candidate-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) and merge-head main CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) both passed all jobs, including Android ARM64 Debug APK package identity and requested-permission checks.


## Android conversation lease vendor-sync — 2026-12-20

- Core PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66) is merged as `d62334eb992f46cc29179e989c9358b4921e244b`; Core main is `e205613b1538482fd0e49e833e14c190940b5b6`. Its lease implementation passed CI [#50538089545](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50538089545): Ruff, disposable PostgreSQL 16 migration and 396 tests.
- Android uses a separate Alembic graph. This candidate introduces Android migration `0010_android_conversation_turn_leases` after `0009_android_agent_action_authorizations`; Core migration 0008 is not copied into the Android chain.
- The Android ChatService now has an implementation candidate for expiring per-conversation leases using conditional SQLite UPDATE statements. Provider I/O is moved outside database transactions; streaming renews leases, checks cancellation and releases only its own lease on failure/disconnect. A stale worker cannot persist after lease replacement.
- Concurrent requests should return a conflict instead of waiting behind a process-local chat mutex. Deletion rejects an unexpired lease. Backup preflight checks the new revision and four lease columns.
- Added regressions cover upgrade from a populated 0009 database, duplicate request rejection, expired owner fencing, active deletion protection and backup-column validation. Exact-head CI and physical-device acceptance are still required before treating these changes as verified.
- No production database, user data, provider secret, signing key or release was modified.


## AUD-015 / Backup compatibility — Android schema 0010 candidate (2026-12-21)

- Draft PR [#62](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/62) adds the Android SQLite revision `0010_android_conversation_turn_leases` after 0009.
- Review identified that requiring only 0010 backups would reject valid backups created by the previous 0009 release. The candidate now accepts the current 0010 schema and the immediately previous 0009 schema only. Lease columns are required for 0010; restored 0009 backups are upgraded on normal AndroidCoreStore initialization.
- Added full-application archive regression `test_legacy_0009_application_backup_restores_and_migrates_to_0010`, proving project and conversation-message preservation after restore and upgrade.
- Current candidate head: `59d1740f00462248ae600ed0941f1ef20f51217c`. Exact-head CI [#50818563510](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50818563510): Ruff passed and FastAPI/SQLite integration passed; Flutter/Kotlin/ARM64 packaging remained in progress at the time of this update.
- The PR remains Draft/open and unmerged. Physical Huawei/Android 10 restore acceptance and independent review remain open.
