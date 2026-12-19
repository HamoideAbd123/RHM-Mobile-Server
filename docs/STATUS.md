# RHM Mobile Server — verified project status

**Verification date:** 2026-12-19  
**Verified main SHA:** `ab9d08ed6a590eea252c38457e35dcba2017e0e9`  
**Application version:** `0.1.14+15`  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

This is the current status snapshot. Main is `ab9d08ed6a590eea252c38457e35dcba2017e0e9`; PR #53 is merged. Main CI [#50478690740](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50478690740) passed both jobs on this exact SHA (Python static analysis and Flutter/Android ARM64 Debug packaging). Earlier dated audit and CI notes below other project documents are historical evidence and must not override this snapshot.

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
| Cloud-only provider policy | PR #50 protects the Android cloud-only discovery/routing boundary; local Ollama is not registered. |
| Signed updater | PR #44 adds a signed release manifest, strict package/platform/ABI/channel/version/hash checks, signer-lineage preflight and per-hop redirect validation. |
| Python quality gate | PR #51 adds pinned Ruff 0.17.8 checks for Android-owned Python and undefined-name checks for the pinned Core Android source slice. |

## CI evidence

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

## Release state

- Production package: `com.rhm.rhm_mobile`; CI Debug package: `com.rhm.rhm_mobile.debug`. A Debug APK must not be installed as an update to Production.
- PR #44 signed-manifest and signer-lineage code is merged. This is not proof that a stable production release has been published or that the target phone can update in place.
- Do not create a production release tag until the original protected signing identity is confirmed and the physical update-in-place test passes. Never generate or rotate the production signing key as a workaround.
- Android's package installer still requires user approval; silent installation is not supported.

## Open review queue

The active code review is [PR #54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54), which implements AUD-011 cursor pagination for Projects and Tasks. Exact-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) passed both jobs: Python static analysis and the Flutter/Android ARM64 pipeline, including widget tests, analysis, Kotlin tests, Debug APK package/permission checks and artifact upload. The PR remains open pending review/merge; the capability is not yet on `main`.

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

AUD-015 for ordinary Core ChatService remains open. The Agent-specific transaction boundary change does not resolve the ordinary chat session held across provider I/O. The pinned Core source remains unchanged; this requires a separate Core-level design and concurrency/WAL-checkpoint acceptance.

## AUD-011 — Project and task cursor pagination candidate (exact-head CI verified; review/merge pending)

- Current main remains on the compatibility list endpoints `GET /projects` and `GET /tasks`, each returning a bounded first slice; the Flutter projects/tasks screens previously did not expose subsequent pages.
- Candidate branch: `feature/cursor-pagination-projects-tasks-2026-12-19`. It adds `/projects/page` and `/tasks/page`, stable `(created_at, id)` keyset cursors, typed Flutter page DTOs and load-more controls. Legacy list endpoints are retained unchanged.
- Regression coverage forces tied creation timestamps to exercise the UUID tie-breaker and checks no duplicate/lost rows across multiple pages; Flutter tests cover page parsing, query parameters and load-more UI.
- PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) remains open and unmerged. Exact-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) passed all jobs on `388da2afe2204d55799e95cb86d294f213d231c6`, including Android ARM64 Debug APK package identity and permissions. The change is not a main-branch capability until reviewed and merged.
