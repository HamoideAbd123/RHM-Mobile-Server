# RHM Android — comprehensive application audit (2026-12-17)

## Baseline and scope

This audit reflects `main` at `60220bf99bf23b5b03d888ee6f057dac57c16e84` (application version `0.1.14+15`, Core source pin `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`). It considers the Flutter UI/API client, embedded FastAPI routes, SQLite/Core adapter, provider lifecycle, update flow, CI and release state. It does not modify the separate RHM Core repository or the production database.

## Findings

### API parity defects proposed for repair in PR #21

| Severity | Finding | Proposed repair |
|---|---|---|
| High | The Projects detail screen calls `GET /projects/{name}/context`, but current main lacks the matching FastAPI route. Opening project details therefore fails at the API boundary. | Add authenticated unversioned and `/api/v1` routes backed by the pinned Core `compile_project_context` function. |
| High | The Tasks UI sends `PATCH /tasks/{id}` to change status/priority, but current main lacks the corresponding route. | Add a strict Pydantic patch contract, SQLite update adapter and a Core `task.updated` audit event. |
| Medium | Provider rename/key-rotation/removal dialogs contain three `BuildContext`-after-async analyzer findings. | Check `mounted` after metadata reads and before opening dialogs. |

PR #21 contains tests for project context aggregation, authorization, unknown projects, task field updates, audit records, invalid/empty patches and missing tasks. Its final CI must pass before the changes are treated as verified or merged.

## Confirmed implemented functionality

- Embedded Kotlin/Chaquopy host and loopback-only FastAPI/Uvicorn.
- App-private SQLite and pinned Core Projects/Tasks, Memory and Conversations/ChatService slices.
- SSE chat and request idempotency.
- Gemini, DeepSeek, OpenAI and dynamic custom OpenAI-compatible provider onboarding.
- Provider key storage through Android secure storage and the private MethodChannel.
- Dedicated app Updates screen, automatic-check preference, release discovery/download and SHA-256 verification.
- Signed production release workflow requiring persistent GitHub Actions signing secrets.

## Confirmed limitations

| Area | Verified state | Required follow-up |
|---|---|---|
| Agent, Audit, Devices, Notifications, MCP and server updates | Not ported into the embedded FastAPI slice; navigation guard hides them in embedded mode. | Port only with Core services, SQLite-compatible persistence/migrations, authorization, client contracts and tests. |
| Dynamic provider URL safety | DNS answers are validated, and redirects are restricted, but resolved IPs are not pinned into the HTTP transport. | Address DNS-rebinding time-of-check/time-of-use or complete a documented security review before production use of untrusted endpoints. |
| Stable Android release | The repository release list contains a draft prerelease without APK/checksum assets. | Configure signing Actions secrets and publish a stable release with the exact expected assets. |
| Physical device | CI does not prove device startup, storage durability, notifications or installer behavior. | Test on the target Huawei/Android 10 phone and other supported Android versions. |
| SQLite backup/restore | No user-facing encrypted backup/restore acceptance path was verified. | Design and test export/import or another reliable recovery path. |
| Live cloud chat | CI uses mocks and does not exercise user-owned credentials, quota or billing. | Test real provider success/failure, cancellation, reconnect and safe credential handling. |

## Architecture/security invariants

- FastAPI remains bound to `127.0.0.1:8765`; application routes require a process-local Bearer token.
- SQLite is app-private; foreign keys, WAL, a five-second busy timeout and NORMAL synchronous policy are enabled.
- Core source pin stays unchanged; the separate Core repo is not modified.
- Provider keys never enter SQLite, API responses, logs or source control.
- SQLite concurrency uses explicit per-conversation serialization; do not assume PostgreSQL row locks.
- Debug and production package IDs/signatures differ; package identity and signing key must remain stable for production upgrades.
- Android package installation still requires user approval.

## Acceptance checklist

- [ ] PR #21 is reviewed and merged only after CI passes on the exact head.
- [ ] Project context and task update pass on a real phone.
- [ ] Memory CRUD/search, conversation CRUD/history and streamed chat pass on the phone.
- [ ] Cold start, runtime restart and process death preserve expected SQLite data.
- [ ] Real cloud provider credential, quota, network, cancellation and reconnect tests pass without exposing secrets.
- [ ] Dynamic provider endpoint DNS-rebinding risk is closed or formally reviewed.
- [ ] A stable signed release is published and the updater verifies assets and SHA-256.
- [ ] Production signed update installs with data preserved.
- [ ] Backup/restore behavior and data-loss expectations are documented and tested.
- [ ] Unsupported full-server modules remain unavailable in embedded Android mode.


## Remediation reconciliation — verified main 2026-12-19

The original findings and baseline above are a dated audit snapshot. This section supersedes the earlier candidate/CI queue with main at `10bbcea2d4edd819c0bdedf789bb126281ec619c`. PR #54 merged AUD-011 on top of PR #53. Both candidate-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) and post-merge main CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) passed all jobs.

| Finding | Current implementation evidence | Status / remaining boundary |
|---|---|---|
| AUD-001 — mobile token sent to mutable server URL | Embedded client is loopback-only and disables redirects for authenticated requests. | Mitigated for the Android embedded runtime; arbitrary remote server URLs remain outside the approved architecture. |
| AUD-004 — DNS rebinding for custom providers | Custom-provider discovery/chat validates public DNS answers, pins the selected IP, preserves Host/SNI and disables redirects/proxies. | Mitigated for the current custom OpenAI-compatible path; not a general outbound egress policy for future MCP. |
| AUD-011 — Project/task pagination | PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) merged as `10bbcea2d4edd819c0bdedf789bb126281ec619c`; authenticated cursor pages and Flutter load-more controls use stable `(created_at DESC, id DESC)` ordering. | Merged on main. Candidate-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) and merge-head CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) passed full Python/FastAPI/SQLite/Flutter/Kotlin/Android ARM64 verification. Physical-device pagination and filter/refresh acceptance remain open. |
| AUD-011 — Project/task pagination | Authenticated page endpoints and Flutter continuation controls are now in main; legacy list endpoints remain backwards-compatible. | Code merged. Candidate-head and merge-head CI are green. Physical-device acceptance remains open. |
| AUD-012 — Projects/Tasks API parity | Project-context routes, audited task updates, rename/archive/restore and task deletion are integrated. | Implemented in main; physical project/task/audit acceptance remains. |
| AUD-015 — conversation transaction held across provider I/O | PR #47 closes the Agent-specific duplicate-context/transaction issue only. | **Open for ordinary Core ChatService.** Requires a separate Core-level design and concurrency/checkpoint regression tests; do not mark fixed by PR #47 or WAL mode. |
| AUD-016 — Chat streaming/cancellation | PR #40 propagates client disconnect cancellation and closes the active provider response with bounded cleanup. | Implemented in main; physical interruption latency, races and lifecycle acceptance remain. |
| AUD-018 — Agent execution boundary | PR #26 provides one freshly confirmed fixed read-only `project.context` action. PR #47 submits only that approved context and asserts no open DB transaction at provider submission. | Narrow Agent v1 only. No general AgentLoop, model-selected tools, multi-step execution, shell, writes or MCP. Phone acceptance remains. |
| AUD-019 / AUD-020 / AUD-022 — MCP, schema validation and data-flow transparency | No Android MCP transport or remote GitHub pilot is enabled. The Tool Gateway does not imply MCP transport. | MCP remains unimplemented/deferred. A future pilot requires allowlists, scoped credentials, SSRF/egress controls, revocation, untrusted-output handling and audit. |
| AUD-027 — Python quality gate | PR #51 adds pinned Ruff 0.17.8 checks for Android-owned Python and F821/F823 on the pinned Core Android source slice. | Merged; exact-head CI [#50468359976](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50468359976) passed. Continue the gate for future changes. |
| AUD-028 — SQLite backup/migration integrity | PR #46 tests seeded Memory, Conversation and ConversationMessage preservation through both migration paths. PR #49 requires exactly one supported Alembic revision row in backup/restore preflight. | Code and automated regression coverage merged. Physical backup/restore, tamper, wrong-passphrase, interrupted restore and clean-install drill remain open. |
| AUD-029 — updater authenticity and redirects | PR #44 adds signed release manifest verification, package/platform/ABI/channel/version/hash checks, per-hop redirect validation and installed signer-lineage preflight. | Merged; exact-head CI [#50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772) passed. Original signing identity and update-in-place still require security and device acceptance. |
| AUD-030 — ambiguous provider key detection | PR #48 adds local hints for `AIza` and `sk-proj-`; ambiguous/unknown formats require explicit user selection and single-destination validation. | Merged; exact-head CI [#50465580412](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465580412) passed. Hints do not prove provider identity. |
| AUD-031 — local provider inference leakage | PR #50 tests Android discovery/routing uses only cloud providers and never invokes Ollama discovery. | Merged; exact-head CI [#50466730747](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50466730747) passed. |
| Voice and mobile lifecycle acceptance | PR #40 includes push-to-talk and Chat/SSE cancellation. | Code merged; Arabic/Sudanese recognition, offline language availability, permissions and lifecycle interruption remain physical-device tests. |

## Current acceptance boundary

A passing CI run is not a substitute for target-phone testing, real provider credentials, production signer continuity or update-in-place data preservation. The current outstanding phone/release gates are tracked in [STATUS.md](STATUS.md), [ROADMAP.md](ROADMAP.md) and [NOTION_SPEC_IMPLEMENTATION_2026-12-17.md](NOTION_SPEC_IMPLEMENTATION_2026-12-17.md).

## AUD-032 — Runtime schema revision reporting could mask invalid Alembic state

- **Priority:** P2 (data-integrity diagnostics).
- **Finding:** the old `AndroidCoreStore.schema_revision` queried `SELECT version_num FROM alembic_version LIMIT 1`, which ignored additional revision rows and reported empty/unsupported states ambiguously.
- **Impact:** authenticated runtime diagnostics could report an arbitrary or unsupported revision for a database whose migration state is invalid.
- **Remediation:** PR [#53](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/53) reads every revision row and requires exactly one supported Android revision (`0009_android_agent_action_authorizations`). Runtime upgrade, status reporting and backup validation now use the shared `ANDROID_SCHEMA_REVISION` constant.
- **Verification:** PR #53 merged as `ab9d08ed6a590eea252c38457e35dcba2017e0e9`; exact-head CI [#50475737608](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50475737608) passed both jobs. Regression coverage rejects empty, unsupported-single and multi-revision states and verifies reporting after recovery.
- **Scope:** no migration, pinned Core source, production database, provider key or signing material was changed.

AUD-032 is resolved by merged PR #53: runtime schema reporting, migration target and backup validation now share one supported Android revision constant; exact-head CI #50475737608 passed. AUD-015 remains independently open for ordinary Core ChatService transaction lifetime. It requires a separate Core-level design and tests; the Android repository must not silently edit the pinned Core slice.


## AUD-011 remediation — PR #54 merged (2026-12-19)

- PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) adds cursor pagination for Projects and Tasks without changing the existing array endpoints.
- Pagination order is stable `created_at DESC, id DESC`, with 1–100 item page bounds, strict opaque cursor parsing, optional project filter for tasks and a continuation control in each Flutter screen.
- Python regression tests create multiple pages with tied timestamps to validate the UUID tie-breaker and prove no duplicate/omitted records; API and widget tests validate response contracts and load-more behavior.
- Exact-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) passed on code/test head `388da2afe2204d55799e95cb86d294f213d231c6`, including the Android ARM64 Debug APK and package/permission checks. PR #54 was squash-merged as `10bbcea2d4edd819c0bdedf789bb126281ec619c`; merge-head CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) passed. AUD-011 is implemented in main, but target-phone acceptance is still required before release.


## AUD-023 remediation candidate — truthful speech privacy disclosure (2026-12-19)

- **Finding remains open.** `speech_to_text` forwards the `onDevice` request to Android, but a known language or successfully initialized recognizer does not establish that the microphone stream stayed on the device. The installed service and Android API level affect whether a dedicated on-device recognizer is available.
- **Change candidate:** branch `fix/voice-offline-recognition-disclosure-2026-12-19`. Settings now calls this a request for local processing and warns that network access is not guaranteed to be avoided. Chat status uses cautious wording. Voice Diagnostics explains that available locales and initialization are not offline proof. Shared copy is covered by Flutter unit tests, and the settings screen test checks the displayed wording.
- **Platform reference:** the `speech_to_text` API exposes an `onDevice` option, while its Android implementation has API-level-dependent on-device recognizer behavior. See [SpeechListenOptions](https://pub.dev/documentation/speech_to_text/latest/speech_to_text/SpeechListenOptions-class.html), [upstream maintainer discussion](https://github.com/csdcorp/speech_to_text/issues/264) and [Android plugin implementation](https://github.com/csdcorp/speech_to_text/blob/main/speech_to_text/android/src/main/kotlin/com/csdcorp/speech_to_text/SpeechToTextPlugin.kt). The upstream `main` source is a platform reference, not a pinned version of the dependency resolved in this app.
- **Acceptance still required:** on the target Huawei/Android 10 device, test the requested locale after disabling Wi-Fi and mobile data; record engine, locale, result and failure behavior when the local pack is missing. Do not close this finding from CI alone.
- **Scope:** no microphone bytes are uploaded by this disclosure change, no provider or server behavior changes, no dependencies or Android permissions changed, no production data or signing material changed.
