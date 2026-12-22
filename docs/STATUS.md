# RHM Mobile Server — verified project status

**Verification date:** 2026-12-22  
**Verified main SHA:** `3c15e41366051e6b33237d977c5d1ce70cdeace5`  
**Application version:** `0.1.14+15`  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

This status snapshot is verified against Mobile `main` at `3c15e41366051e6b33237d977c5d1ce70cdeace5`. PR [#63](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/63) merged on 2026-12-21 and added the Android-specific SQLite conversation-turn lease migration (`0010_android_conversation_turn_leases`) plus lease-aware chat persistence and cancellation/retry coverage. Exact-main CI [#50887574446](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50887574446) passed both jobs: pinned Ruff checks, FastAPI/SQLite integration and migration tests, signed-release tooling, Flutter tests and analysis, Kotlin unit tests, Android ARM64 Debug APK build, package/permission verification and artifact upload. The CI APK is a Debug test artifact, not a production release. Application version remains `0.1.14+15`; no production tag or release was created. Physical-device and live-provider acceptance remain separate gates.

## Current architecture

RHM Mobile is a standalone Android application with Flutter UI, Kotlin lifecycle/platform integration, in-process Chaquopy CPython, embedded FastAPI bound to `127.0.0.1:8765`, app-private SQLite and local file blobs. AI inference uses cloud providers only. The Android target does not require Termux/PRoot/Debian, PostgreSQL, a LAN listener, local Ollama or a guaranteed 24/7 background daemon. The separate RHM Core repository and its source pin are unchanged.

## Merged implementation and hardening

| Area | Verified state in main |
|---|---|
| Embedded runtime and local API | Kotlin/Chaquopy host, loopback FastAPI, process-local authentication and app-private SQLite are integrated. |
| Core app features | Projects, Tasks, Memory, Conversations, Chat/SSE, Activity, local Files and encrypted full-app Backup/Restore are integrated. |
| Chat cancellation and voice | PR #40 merged Chat/SSE disconnect cancellation and push-to-talk. PTT is not full-duplex voice. |
| Agent v1 | PR #26 provides one freshly confirmed, fixed read-only `project.context` action. PR #47 ensures the provider receives only the approved Tool Gateway context and that no SQLAlchemy transaction is open at provider submission. |
| Agent prompt-injection boundary | The fixed ChatService system policy treats stored memories, project records, documents and tool outputs as untrusted; the Android Agent prompt now adds per-request delimiters around project-context JSON and an adversarial regression test. This is defense-in-depth, not a guarantee that prompt injection is impossible. |
| SQLite migration safety | PR #46 and #53 established the fail-closed single-revision checks through `0009_android_agent_action_authorizations`; PR #63 adds the Android-only `0010_android_conversation_turn_leases` migration and upgrades existing `0009` databases. |
| Conversation turn coordination | PR #63 adds expiring per-conversation SQLite leases, expiry-checked reservation/renewal/persistence, and cancellation cleanup with same-request retry regression coverage. The Android Core source pin remains unchanged. |
| Backup schema validation | PR #49 requires exactly one supported Alembic revision row; empty, unsupported and multi-head snapshots are rejected. |
| Provider onboarding | PR #48 adds narrow local key-format hints; ambiguous keys require explicit provider selection and one destination validation request. |
| Custom provider transport | PR #22 validates all DNS answers and pins discovery/chat/streaming to a selected public IP while preserving Host/SNI and disabling redirects/proxies. Regression tests are in `test_provider_dns_pinning.py`. |
| Cloud-only provider policy | PR #50 protects the Android cloud-only discovery/routing boundary; local Ollama is not registered. |
| Signed updater | PR #44 adds a signed release manifest, strict package/platform/ABI/channel/version/hash checks, signer-lineage preflight and per-hop redirect validation. |
| Python quality gate | PR #51 adds pinned Ruff 0.17.8 checks for Android-owned Python and undefined-name checks for the pinned Core Android source slice. |

## CI evidence

- **Current main after PR #63:** exact SHA `3c15e41366051e6b33237d977c5d1ce70cdeace5`; exact-head CI [#50887574446](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50887574446) passed both jobs. The Android ARM64 Debug APK artifact is ID `17477360552` (89,087,033 bytes); it is a test artifact only.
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

As of 2026-12-22, the Mobile repository has no open pull requests. PR #63 is merged as `3c15e41366051e6b33237d977c5d1ce70cdeace5`. The repository currently has 69 remote branch refs despite the empty PR queue; branch names alone do not establish whether their changes are merged or still useful. A complete branch-by-branch ancestry and content review is still required before classifying or deleting old refs. No unreviewed branch has been force-merged as part of this status update.

## Deferred by product decision

Desktop runtime, multi-device synchronization, Tailscale, PostgreSQL continuity, local inference/Ollama, inbound MCP, general AgentLoop/write-capable tools and guaranteed 24/7 Android server operation remain separate product decisions. They must not be silently added to the Android MVP.

## Engineering guardrails

- Start new work from current `main` and keep each change reviewable.
- Require exact-head CI and security review; require physical-device acceptance for Android lifecycle, provider, data, signing and installation behavior.
- Keep the Core source pin unchanged unless a separate reviewed migration decision authorizes a change.
- Keep API keys, bearer tokens, signing keys, passphrases and production data out of Git, CI logs/artifacts, backups and Notion.
- Never report a device, live-provider or production-release acceptance step as complete without observed evidence.

## SQLite runtime revision reporting — PR #53 historical checkpoint (2026-12-19; superseded by PR #63)

- PR [#53](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/53) merged to main as `ab9d08ed6a590eea252c38457e35dcba2017e0e9`.
- Exact-head CI [#50475737608](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50475737608) passed both workflow jobs.
- Runtime status now requires exactly one supported `alembic_version` row: `0009_android_agent_action_authorizations`; empty, unsupported and multi-head states fail closed. The migration target, runtime status and backup validator share `ANDROID_SCHEMA_REVISION`.
- Regression coverage exercises empty, unsupported single, multiple and recovery-to-supported states. No migration, production data or pinned Core source changed.

AUD-015 is being addressed in separate Core Draft PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66). Current Core PR branch tip is `c3602ebf58b47e80cfebd50b432397f53218c7c8` (documentation-only follow-up after verified code/test head `df4ada276f1bda70f287a29dda58932b043c81a7`). Latest branch-tip CI [#50538089545](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50538089545) passed Ruff, migration 0008 on disposable PostgreSQL 16, and **396 tests in 12.22 seconds**; exact code/test-head CI [#50537911764](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50537911764) also passed **396 tests in 14.85 seconds**. The Core fix adds expiring per-conversation leases, expiry-checked compare-and-set persistence, disconnect/error cleanup, and explicit `unknown` provenance for legacy assistant messages. PR #66 remains Draft/open and is not merged or deployed.

The earlier Mobile vendor-sync blocker was closed by PR #63 on 2026-12-21. Mobile remains pinned to Core `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f` and adds its own Android migration `0010_android_conversation_turn_leases` after `0009_android_agent_action_authorizations`. Core migration 0008 was not copied into the Android tree, and the Core source pin was not changed. Automated tests cover clean-schema setup, upgrade from Android revision 0009 and chat-history preservation; physical-device interruption, concurrency and backup/restore acceptance remain open.

## AUD-011 — Project and task cursor pagination (merged to main)

- Main now exposes authenticated `GET /projects/page` and `GET /tasks/page` (including `/api/v1` aliases) with stable keyset cursors; the legacy `GET /projects` and `GET /tasks` array endpoints remain backwards-compatible.
- PR #54 was reviewed against stable `(created_at, id)` keyset ordering, strict bounded cursors, filter/refresh race handling and the unchanged legacy array contract. Flutter screens now include typed page DTOs and explicit load-more controls.
- Regression coverage forces tied creation timestamps to exercise the UUID tie-breaker and checks no duplicate/lost rows across multiple pages; Flutter tests cover page parsing, query parameters and load-more UI.
- PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) merged as `10bbcea2d4edd819c0bdedf789bb126281ec619c`. Candidate-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) and merge-head main CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) both passed all jobs, including Android ARM64 Debug APK package identity and requested-permission checks.


## Reconciliation — Android conversation-turn lease integration (2026-12-22)

- PR [#63](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/63) merged on 2026-12-21 as `3c15e41366051e6b33237d977c5d1ce70cdeace5`; it reapplied the Android SQLite lease work onto current Mobile main.
- The Android-only migration `0010_android_conversation_turn_leases` adds lease ID, request ID, request hash and expiry fields to conversations. It remains separate from Core/PostgreSQL migration history.
- ChatService now reserves and renews per-conversation leases, prevents a replaced/expired worker from persisting a turn, and releases leases on cancellation/error. Regression coverage includes lease cleanup after stream cancellation, same-request retry, migration from `0009` while preserving chat history, and backup acceptance of the current revision.
- Exact-main CI [#50887574446](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50887574446) completed successfully: both jobs and all 24 Flutter/Android job steps passed, including Python/SQLite integration tests, Flutter tests/analysis, Kotlin tests, ARM64 Debug APK build and package/permission verification.
- The uploaded Debug APK artifact ID is `17477360552`; it is not a production build. Version remains `0.1.14+15`, and no production release or signing identity was changed.
- Still unverified on the target phone: simultaneous sends, process death during inference, real SSE disconnect/retry, migration of an existing user database, backup/restore after the revision change, live provider credentials and update-in-place.
