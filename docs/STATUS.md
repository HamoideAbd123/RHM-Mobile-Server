# RHM Mobile Server — verified project status

**Status date:** 2026-12-18  
**Main baseline:** `41e00d87aea26d7a1563b8820ccea15790345435`  
**Expanded implementation branch:** `feature/notion-spec-completion-2026-12-17` / PR #22 (open; not merged)  
**Candidate merge commit:** `5fb2735ddc046f529308a0f12e407bc4a5cc34b1` (contains current `main` and the feature branch as parents)  
**Pinned Core source:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`  
**Application version in main baseline:** `0.1.14+15`

## Merged in main

- PR #16: embedded Android runtime feasibility and Core/SQLite foundation.
- PR #17: dynamic cloud-provider onboarding, secure credential bridge, custom OpenAI-compatible providers and provider lifecycle management.
- PR #18: signed Android production release workflow.
- PR #19: automatic app-update settings, diagnostics and download verification.
- PR #21: project-context retrieval and audited Task PATCH/API parity (merged 2026-12-18, merge commit `41e00d87aea26d7a1563b8820ccea15790345435`).

The main baseline contains Flutter, Kotlin/Chaquopy, loopback FastAPI/Uvicorn, app-private SQLite, Projects/Tasks list/create, project context, Task PATCH, Memory CRUD/search, Conversation CRUD/history, Core ChatService/SSE and built-in/dynamic cloud-provider discovery.

## Proposed Notion-spec work in the implementation branch

- Project rename/archive/restore and propagation of project renames to existing conversation scopes.
- Explicit-confirmation task deletion and its UI/audit integration; project context and Task PATCH are already in `main` through PR #21.
- Authenticated Activity feed with filters, pagination and safe payload redaction.
- App-private Files repository with allowlisted uploads, 10 MiB size bound, file-signature checks, SHA-256 verification, explicit delete and text/image/PDF previews.
- Owner-scoped Agent profiles, explicit project grants, planned runs, human approval records and multi-agent DAG plan persistence using pinned Core contracts.
- Full encrypted application backup containing SQLite and local file blobs, with AES-256-GCM/PBKDF2, manifest/hash/schema validation and recovery copies.
- Updated README, API contract, architecture, backup guide and Notion implementation matrix.

**Important execution boundary:** the main baseline still has only the Agent control plane. A separate feature candidate (`feat/agent-readonly-runtime-v1-2026-12-18`) adds one confirmed, fixed `project.context` read-only run through the pinned Tool Gateway, one bounded cloud summary, cancellation checkpoints and startup recovery. It is not general AgentLoop, multi-agent execution or MCP, and it is not in main or a published APK until its PR passes CI/review and is merged. An approved review record is never an execution token.

The PR #22 branch-only features are not in `main` or any published APK. PR #22 remains open and must pass CI on its exact latest head and code review before merge. Do not expect the new Activity, Files, Agent-planning or full-backup screens/routes in an installed APK until PR #22 is merged and a new signed production release is published.

## CI evidence and limitations

The candidate merge commit above triggered a new CI run. The run must be checked against the exact latest branch SHA; do not treat queued, in-progress, cancelled, or older runs as proof of success. Earlier intermediate heads had failures during development; those results do not determine the result for the current candidate.

CI must pass all of:
1. Python FastAPI/Core SQLite integration tests, including project/task, activity, Agent control-plane/DAG, local file and full backup/restore cases.
2. Flutter API, widget tests and static analysis.
3. Kotlin runtime/backup crypto unit tests.
4. Android ARM64 debug packaging and package identity checks.

Even green CI does not validate Chaquopy on a physical phone, real provider keys, Android document picker/MediaStore, process death during full restore, low-storage behavior or update-in-place data retention.

## Remaining embedded-runtime gaps

- General AgentLoop execution, LLM-selected tools, multi-step tool loops and parallel multi-agent scheduling are not implemented. The feature candidate has only single-tool read-only project-context execution with concurrency admission and restart recovery. Current Agent runs are planned records only.
- MCP client/transport, registry, tools, resources/prompts and Core Tool Gateway invocation are not integrated.
- Full-duplex realtime voice, VAD, provider cancellation, reconnect/recovery and Arabic/Sudanese acceptance remain incomplete.
- Cross-device synchronization is deferred by the December 15 standalone decision.
- Device administration, notifications and server-side Python/Next.js update operations are not mounted in the embedded API.
- Core Task has no due date, dependencies, assignee or recurring schedule fields; do not claim these exist.

The embedded navigation gate may expose Activity, local Files and Agent planning/approval screens from this proposed branch, but must continue to hide unsupported execution, MCP, Devices, Notifications and server-update destinations.

## Agent read-only execution candidate

- Branch: `feat/agent-readonly-runtime-v1-2026-12-18`.
- Scope: one confirmed `project.context` read-only operation followed by one cloud response; no write tools, MCP, shell or arbitrary tool selection.
- SQLite revisions: `0008_android_readonly_agent_runtime` and `0009_android_agent_action_authorizations`; Android startup upgrades to this revision and recovers interrupted runs as failed, not replayed.
- This candidate is not merged to `main`; its CI and device acceptance are still required.

## Release state

The signed production release workflow and in-app update diagnostics are merged, but a workflow is not a published release. Verify the actual stable tag, latest GitHub Release and APK/checksum assets before claiming an APK is available. Android update installation requires user approval through the package installer on normal personal devices.

## Device acceptance checklist

Still required on the user's phone:
- Cold start, embedded server start/stop and restart after Android kills the app.
- Project context/rename/archive, task edit/delete, Memory CRUD, conversation history and streamed chat.
- Real Gemini/DeepSeek/OpenAI requests, quotas, rate limits and network-failure behavior.
- Activity filters/pagination and audit redaction.
- File uploads, Arabic filenames, document preview, delete, storage exhaustion and file integrity validation.
- Full app backup and restore on the same and a clean second installation, including local file contents, wrong-passphrase and tamper rejection.
- Agent profile/grant/plan/approval persistence across app process death; verify no external operation is executed.
- Signed update over the previous production version with SQLite, file blobs and secure-stored provider keys preserved.
- Arabic RTL, English LTR, voice permissions, low-memory and storage-limit behavior.

## Explicit guardrails

- No changes to the separate Core repository.
- No direct unreviewed changes to `main`.
- No stable release or signed APK claim without verifying GitHub Release assets.
- No API keys, tokens, passphrases, private keys or signing secrets in repository code, test fixtures or logs.
