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


## Remediation reconciliation — 2026-12-19

This section maps the dated static findings to verified current implementation. It does not retroactively certify the entire application or close findings that still require a separate gate.

| Finding | Current evidence | Status / boundary |
|---|---|---|
| AUD-001 — shared mobile token sent to mutable server URL | The Flutter client validates the server as loopback-only and disables redirects for authenticated requests. Device-pairing and per-device identity are separate work. | Mitigated for embedded Android. Remote mobile-server use remains blocked; do not re-enable arbitrary server URLs with a shared token. |
| AUD-004 — DNS rebinding for custom providers | The pinned Android provider slice resolves all DNS answers, rejects any non-global address, pins the chosen IP while preserving Host/SNI, disables redirects and bypasses environment proxies. | Mitigated for current custom OpenAI-compatible discovery/chat path. This is not network egress control for future MCP servers. |
| AUD-012 — Projects/Tasks CRUD and API parity | PR #21/#22 added project-context API parity, audited task updates, rename/archive/restore and task deletion. | Implemented in main; physical project/task/audit acceptance remains. |
| AUD-015 — conversation transaction held across provider I/O | Core conversation_chat still performs reads and provider completion inside one session scope. The Agent v1 path in PR #47 avoids a second context read and asserts no transaction is open at the Agent provider boundary, but does not refactor ordinary ChatService. | Open for ordinary ChatService. Do not close based on WAL mode or PR #47. Requires a Core-level contract/design change and concurrency/checkpoint tests; pinned Core source has not been changed. |
| AUD-016 — Chat streaming/cancellation | PR #40 merged cancellation propagation from mobile disconnect through FastAPI/Core adapter to close the active provider HTTPX response, with bounded cleanup. | Implemented in main; interruption latency, races and process lifecycle still require device acceptance. |
| AUD-018 — Agent execution / AgentLoop | PR #26 merged one fixed freshly confirmed read-only project.context action through Tool Gateway and one cloud summary. PR #47 proposes a single authorized context payload and transaction-boundary assertions. | Narrow Agent v1 only; not a general AgentLoop, LLM-selected tools, multi-step execution or MCP. PR #47 remains a candidate until exact-head CI/review. |
| AUD-019 / AUD-020 / AUD-022 — MCP integration, schema validation and data-flow transparency | Android MCP client/server and external GitHub pilot are not present in main. Core Tool Gateway does not by itself mean MCP transport is enabled. | Open / not implemented in Android. Keep hidden until allowlists, OAuth/client scopes, SSRF/egress, revocation, untrusted-output handling and audit gates are designed and tested. |
| AUD-027 — CI and static analysis | PR #45 adds pinned Ruff 0.17.8 correctness checks to Android-owned Python and F821/F823 undefined-name checks to the pinned Core Android slice. Exact head 80ead3725f627f28456e433fda0457b918528437 passed full CI in run [#50464565134](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50464565134). | Automated lint gate passed on that exact candidate head; PR remains open. Coverage threshold, web E2E, native-device and production-build acceptance are separate work. |
| AUD-028 — backup/restore acceptance | PR #22 merged encrypted full-app backup/restore code, with SQLite and local file manifests, integrity checks and interrupted-restore journaling. PR #46 adds both-branch SQLite migration data-preservation tests. | Host/code coverage improved; wrong passphrase, tamper, interrupted restore, clean install and file-blob integrity still require a physical-device acceptance drill. |

### Current candidate review queue

- PR #44 — signed updater manifest, signer lineage and per-hop redirect validation; current exact-head CI still in progress.
- PR #45 — pinned Python static-analysis gate; exact head passed full CI, PR open.
- PR #46 — seeded data-preservation tests from both SQLite migration branch heads; newest exact-head CI is running.
- PR #47 — single Agent context payload and no open transaction at provider submission; exact-head CI is running.
- PR #48 — unit-tested local provider-key format hints without ambiguous multi-vendor probing; exact-head CI is running.

A finding is closed only when its stated acceptance criteria pass. PR review/CI status does not replace physical Android, live-provider, backup/restore or update-in-place acceptance.


### AUD-028 backup-schema validation follow-up — PR #49

A second backup-validation issue was identified after the earlier audit reconciliation: `_inspect_database_snapshot` used `LIMIT 1` when reading `alembic_version`. That could accept a malformed/multi-head SQLite snapshot if one returned row happened to be supported. PR [#49](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/49) removes the limit, requires exactly one Alembic revision row, and adds a regression test inserting a second row into an otherwise valid snapshot. Current head `a9e83b7d77889f406abf9290d7c30363c52d6397`; host FastAPI/SQLite test has passed in exact-head CI [#50465807934](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465807934), while ARM64 and Flutter/Kotlin/APK gates remain in progress. PR #49 is open/unmerged.

### Architecture documentation correction — legacy Termux material

The older tail of `SECURITY.md` described a Termux RUN_COMMAND bridge, boot monitor and `specialUse` foreground service as if they were current target requirements. This conflicts with the current app: `AndroidManifest.xml.template` does not request the Termux permission, and `RhmEmbeddedPythonRuntime.kt.template` owns in-app Chaquopy startup and explicitly is not a boot service. PR #43 now replaces those stale instructions with the current embedded-runtime boundary. No claim is made that every legacy Termux script in the repository has been removed.
