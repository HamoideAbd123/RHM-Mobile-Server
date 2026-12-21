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
| Dynamic provider URL safety (original 2026-12-17 baseline) | At baseline SHA `60220bf99bf23b5b03d888ee6f057dac57c16e84`, DNS answers were validated but the HTTP transport did not pin the resolved IP. | Historical finding; superseded by the merged PR #22 mitigation and internal source-level review recorded below. |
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
- [x] AUD-004 custom-provider DNS rebinding is mitigated in main through PR [#22](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/22) and covered by regression tests; an internal source-level review is recorded below (independent third-party review remains a separate release gate).
- [ ] A stable signed release is published and the updater verifies assets and SHA-256.
- [ ] Production signed update installs with data preserved.
- [ ] Backup/restore behavior and data-loss expectations are documented and tested.
- [ ] Unsupported full-server modules remain unavailable in embedded Android mode.


## Remediation reconciliation — verified main 2026-12-19

The original findings and baseline above are a dated audit snapshot. This section supersedes the earlier candidate/CI queue with main at `0e7c81de31e0c27b3053473fd0630258a638f76a` (PRs #53–#57 and #59 merged). PR #57's speech-privacy correction passed exact-head CI [#50522942459](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50522942459); PR #59's Wi-Fi-only updater guard passed exact-head CI [#50527603911](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50527603911). Main CI [#50528896689](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50528896689) is running: Python static analysis passed and the Flutter/Android job is building the ARM64 Python wheel.

| Finding | Current implementation evidence | Status / remaining boundary |
|---|---|---|
| AUD-001 — mobile token sent to mutable server URL | Embedded client is loopback-only and disables redirects for authenticated requests. | Mitigated for the Android embedded runtime; arbitrary remote server URLs remain outside the approved architecture. |
| AUD-004 — DNS rebinding for custom providers | PR [#22](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/22) merged the validated-IP transport and regression tests; merge-head workflow [#50240995098](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50240995098) passed. | **Mitigated for the current custom OpenAI-compatible path.** Future MCP or other outbound integrations still require their own egress/SSRF policy. |
| AUD-011 — Project/task pagination | PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) merged as `10bbcea2d4edd819c0bdedf789bb126281ec619c`; authenticated cursor pages and Flutter load-more controls use stable `(created_at DESC, id DESC)` ordering. | Merged on main. Candidate-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) and merge-head CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) passed full Python/FastAPI/SQLite/Flutter/Kotlin/Android ARM64 verification. Physical-device pagination and filter/refresh acceptance remain open. |
| AUD-011 — Project/task pagination | Authenticated page endpoints and Flutter continuation controls are now in main; legacy list endpoints remain backwards-compatible. | Code merged. Candidate-head and merge-head CI are green. Physical-device acceptance remains open. |
| AUD-012 — Projects/Tasks API parity | Project-context routes, audited task updates, rename/archive/restore and task deletion are integrated. | Implemented in main; physical project/task/audit acceptance remains. |
| AUD-015 — conversation transaction held across provider I/O | Core Draft PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66) implements expiring per-conversation leases, unexpired-lease compare-and-set persistence, disconnect cleanup and explicit unknown provenance for legacy turns. Verified code/test head `df4ada276f1bda70f287a29dda58932b043c81a7` and latest docs branch tip `c3602ebf58b47e80cfebd50b432397f53218c7c8` both pass CI; latest branch-tip run #50538089545 passed 396 tests. | **Core fix verified in CI but still Draft/unmerged. Mobile finding remains open.** Android migration graph differs: Android 0008/0009 are not Core 0008. Requires separate SQLite vendor-sync after 0009, backup-validator/schema revision update, independent review and target-device acceptance. |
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

AUD-032 is resolved by merged PR #53: runtime schema reporting, migration target and backup validation now share one supported Android revision constant; exact-head CI #50475737608 passed. AUD-015 is being addressed in separate Core Draft PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66); it is not merged or deployed, and the Android repository must not silently edit the pinned Core slice.


## AUD-011 remediation — PR #54 merged (2026-12-19)

- PR [#54](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/54) adds cursor pagination for Projects and Tasks without changing the existing array endpoints.
- Pagination order is stable `created_at DESC, id DESC`, with 1–100 item page bounds, strict opaque cursor parsing, optional project filter for tasks and a continuation control in each Flutter screen.
- Python regression tests create multiple pages with tied timestamps to validate the UUID tie-breaker and prove no duplicate/omitted records; API and widget tests validate response contracts and load-more behavior.
- Exact-head CI [#50483856256](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50483856256) passed on code/test head `388da2afe2204d55799e95cb86d294f213d231c6`, including the Android ARM64 Debug APK and package/permission checks. PR #54 was squash-merged as `10bbcea2d4edd819c0bdedf789bb126281ec619c`; merge-head CI [#50486422384](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50486422384) passed. AUD-011 is implemented in main, but target-phone acceptance is still required before release.


### AUD-004 — internal source-level verification of custom-provider DNS pinning

PR #22 was merged on 2026-12-18 as part of the Android implementation; merge commit `e2f1779a1af562e5e8f5dd7f4888f2d04e002095` passed main CI [#50240995098](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50240995098).

The current implementation was reviewed in `mobile/android/python/rhm/core/provider_registry.py` and `mobile/android/python/rhm/core/providers.py`:

- URL validation requires HTTPS, rejects embedded credentials, query/fragment, literal IP destinations and local/internal suffixes, and validates the port.
- `pin_custom_base_url` resolves the hostname once using `getaddrinfo`, rejects the host if any returned address is not globally routable, then constructs the transport URL with a selected validated IP literal.
- Discovery, non-streaming chat and streamed chat use that pinned IP while retaining the configured hostname in HTTP `Host` and the TLS `sni_hostname` extension.
- The custom-provider HTTPX clients disable redirects and environment proxies (`follow_redirects=False`, `trust_env=False`).
- `mobile/android/python-tests/test_provider_dns_pinning.py` covers IPv4 and IPv6 pin formatting, mixed public/private DNS rejection, pinned discovery, pinned chat and SSE streaming, Host/SNI preservation and proxy/redirect settings.

This closes the application-level DNS-rebinding gap for the current custom OpenAI-compatible provider path. The tests use deterministic DNS/client doubles; they do not claim live third-party provider availability or establish a universal network egress policy. Future MCP/remote transports remain separately gated.


## AUD-023 disposition after PR #57 merge — 2026-12-19

- PR [#57](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/57) is merged as `1f3a08d5c4bef4be5a049401b21f24ee750ddfac`; exact-head CI [#50522942459](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50522942459) passed both jobs.
- The correction is a truthful UX/privacy disclosure: Android `onDevice` is described as a request rather than proof that microphone audio stayed on-device. Chat and Voice Diagnostics do not infer offline processing from locale availability or recognizer initialization.
- No offline speech model/language pack is bundled by this change. AUD-023 remains open for physical acceptance on Huawei/Android 10 with Wi-Fi and mobile data disabled, selected-locale recognition, and missing-local-language fail-closed behavior.


## AUD-029 follow-up — Wi-Fi-only updater guard merged (2026-12-19)

- PR [#59](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/59) is merged as `0e7c81de31e0c27b3053473fd0630258a638f76a`; exact-head CI [#50527603911](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50527603911) passed both jobs, including Flutter unit/widget tests, Kotlin, Android ARM64 Debug APK and requested-permission checks.
- The Update Center now exposes an opt-in persisted Wi-Fi-only APK payload preference. Native Android checks whether the active network advertises the Wi-Fi transport; unknown/error states fail closed. Stream checks occur before the first APK chunk and approximately once per MiB, followed by the signed-manifest check.
- This is a bounded application-level guard, not OS-level network binding; data already in flight can still arrive at the moment of a network transition. Metadata polling remains connected-network work and does not download/install APKs in the background.
- Physical acceptance remains open for Wi-Fi-to-cellular transition, resume after Wi-Fi returns, VPN behavior and settings persistence on Huawei/Android 10.


## Current reconciliation — 2026-12-19 after PR #60

- **Verified Mobile main:** `1b3c48467d57ad615145e2a1afab84bb64c4bc2b`. PR [#60](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/60) is merged. Exact post-merge CI [#50530766094](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50530766094) passed both jobs: Ruff/undefined-name checks; FastAPI/SQLite and release signing tests; ARM64 Python wheel; Flutter unit/widget tests and analysis; Kotlin runtime tests; Android ARM64 Debug APK/package identity checks.
- **Debug artifact:** `rhm-mobile-android-arm64-debug`, ID `17327072555`, 89,083,414 bytes; archive digest `sha256:5dd33bcc1421c2f358d82bca3d9493a30fc59ef60642befe063522ce9f9ea7d4`. This is package `com.rhm.rhm_mobile.debug`, not a production APK. No production tag, signer action or release occurred.
- **Backup disclosure:** restore replaces both the app-private SQLite database and local RHM file tree; later changes not in the selected backup are not retained. Provider API keys are excluded from the archive and remain unchanged by restore. Kotlin and Flutter regression tests cover the 12–1,024 passphrase boundary and mismatch/error paths.
- **AUD-015:** Core Draft PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66) at `5d191a1416ac88df8ebb18bbc5698310fe2c6e12` separates provider I/O from database transactions using a per-conversation expiring lease. Exact-head Core CI [#50483144060](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50483144060) passed Ruff, migration 0008 in disposable PostgreSQL 16 and 392 tests. PR #66 remains Draft/open and migration 0008 has not been applied to a personal or production database.
- **Integration boundary:** Mobile still vendors Core `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f` and has a distinct Android migration head `0009_android_agent_action_authorizations`. Migration/field reconciliation, backup compatibility, Android CI and physical-device tests are required in a separate reviewed vendor-sync change.
- **Still open on target device:** same-phone and clean-install backup/restore; tamper/interruption/low-storage/file-blob integrity; Wi-Fi-to-cellular/VPN and resume; offline speech recognition; live Gemini/OpenAI/DeepSeek calls; and production signer-continuity/update-in-place. Automated CI is not evidence that these physical gates passed.


## AUD-015 latest reconciliation — 2026-12-20

- Core PR [#66](https://github.com/HamoideAbd123/rhm-personal-ai-core/pull/66) remains Draft/open and unmerged. Current branch tip is `c3602ebf58b47e80cfebd50b432397f53218c7c8`; verified code/test head is `df4ada276f1bda70f287a29dda58932b043c81a7`.
- Latest branch-tip CI [#50538089545](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50538089545) passed Ruff, Core migration 0008 on disposable PostgreSQL 16 and 396 tests in 12.22 seconds. Exact code/test-head CI [#50537911764](https://github.com/HamoideAbd123/rhm-personal-ai-core/actions/runs/50537911764) also passed 396 tests in 14.85 seconds.
- The Core change covers transaction-free provider I/O, expiring conversation leases, lease-expiry fencing on final persistence, failure/disconnect cleanup and legacy provider/model provenance labelled `unknown` at service and API/history layers.
- **Mobile is not fixed yet.** Mobile remains pinned to Core `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`; Android migration head is `0009_android_agent_action_authorizations`. Core migration `0008_conversation_turn_leases` is based on Core `0007_device_pairing_sessions`; Android has a different `0008_android_readonly_agent_runtime` based on `0007_android_local_files`. Do not copy Core 0008 into Android or silently change the vendored pin.
- A separate Mobile vendor-sync PR must create an Android-specific SQLite revision after 0009, update the vendored model/service and the shared schema/backup revision gate, and verify clean install, upgrade from 0009, conversation preservation, concurrency, backup/restore and rollback before device acceptance.
- No personal or production database has been migrated. No production release or signing material changed.
