# RHM Comprehensive Project Evaluation and Remediation

**Audit date:** 2026-12-23

**Audited branch:** `fix/provider-errors-and-mutation-guards`

**Audited Mobile commit:** `69a3a75c48b99c8dbbec5a414ae51ed867294c06`

**Pinned RHM Core commit:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

**Private Core repository:** `HamoideAbd123/rhm-personal-ai-core`

**Private Core default branch observed:** `d824c4d998a00c53701c7e2a1ccff23fc8398f8c`

## 1. Executive assessment

RHM Mobile has a coherent target architecture: Flutter owns the interface and API client, Kotlin owns Android lifecycle and secure platform bridges, Chaquopy hosts a narrow FastAPI/Core slice, SQLite owns persistent local data, and AI inference remains cloud-only. The implementation is substantially broader than a prototype: it includes projects, tasks, Memory, conversations, streamed chat, local files, Agent v1, encrypted backup/restore, provider onboarding, signed updater logic, migration coverage and a security-oriented test suite.

The project is not ready to be described as release-complete. Automated checks are strong, but live-provider behavior, target-phone lifecycle behavior, update-in-place, backup/restore, speech, large-text and real visual-device acceptance remain open. The most important confirmed repository issues are inconsistent legacy ports and URLs, stale documentation status labels, legacy Termux/runtime code that can confuse maintenance and review, and unreviewed drift between the pinned Core slice and the private Core main branch.

No evidence of a live secret, exposed bearer token or provider key was found in the audited working tree or staged diff.

## 2. Scope and method

Reviewed areas:

- Repository-wide documentation and audit/roadmap records
- Flutter application, navigation, theme, API clients and widget tests
- Kotlin Android runtime, manifest, secure storage bridge and native backup/update code
- Embedded Python/FastAPI routes and adapter boundaries
- Vendored RHM Core slice and source pin
- Alembic migrations and SQLite runtime behavior
- Provider registry, routing, DNS pinning and chat streaming
- Agent v1, local files and activity/audit paths
- Current private RHM Core default branch and release comparison metadata
- Git branch/worktree state, test output and static analysis

The private Core repository is read as a source-of-truth dependency only. It was not modified.

## 3. Architecture evaluation

| Area | Assessment | Main evidence |
|---|---|---|
| Android host | Strong | Kotlin starts Chaquopy, owns the private MethodChannel and loopback runtime token |
| Embedded API | Strong | FastAPI binds to `127.0.0.1:8765`; application routes require Bearer auth |
| Database | Strong baseline | SQLite app-private storage, foreign keys, WAL, busy timeout and NORMAL sync policy |
| Core integration | Controlled | Pinned source, narrow imports and Android store/adapters; not a full Core API entrypoint |
| Chat and conversations | Strong baseline | Idempotency, project scope, SSE, cancellation and SQLite lease protection |
| Cloud providers | Strong hardening | Cloud-only routing, DNS/IP pinning, redirect/proxy disablement and safe failures |
| Local files | Strong baseline | Opaque keys, size/type/signature checks and hash verification |
| Agent v1 | Deliberately bounded | Fixed read-only `project.context` action, confirmation, grants and one-active-run admission |
| Backup/restore | Strong automated baseline | SQLite/file bundle validation and AES-GCM encryption; physical acceptance remains |
| UI/design | Improving | Central theme now covers cards, dialogs, menus, bottom sheets, snackbars and shared section headings |
| Release/update | Strong code controls, weak deployment evidence | Manifest/signature checks exist; stable production assets/signing continuity remain unverified |

## 4. Confirmed findings and required remediation

### AUD-MOB-001 — P1: stale port and legacy-server text in the active Android UI

**Evidence**

- `RhmApiClient.defaultServerUrl` is `http://127.0.0.1:8000`.
- The embedded runtime is `http://127.0.0.1:8765`.
- `chat_screen_connection.dart`, `control_center_screen.dart`, settings text and connection dialogs contain some `8000` references.
- The Android embedded path starts the native server and replaces the address with the returned `baseUrl`; therefore normal Android startup generally avoids the stale default. It remains misleading and can become active in legacy fallback or non-Android path.
- `RhmRuntimeService.kt.template` checks `127.0.0.1:8000/health`, while the accepted embedded runtime is 8765.

**Impact**

Users can be told to connect to or troubleshoot the wrong port, and legacy/runtime templates can start health monitoring against a server that was never generated or has a different port.

**Remediation**

1. Use one exported constant for all loopback server endpoints, defaulting Android to 8765.
2. Remove 8000 from active Android UI and replace it with the native runtime's returned base URL.
3. Keep 8000 only in explicitly labeled historical/desktop-legacy code, or remove it once the legacy path is deleted.
4. Add widget/API tests that assert no embedded UI or native health check uses 8000.

### AUD-MOB-002 — P1: private Core main has substantial unreviewed drift from the Mobile pin

**Evidence**

The private Core comparison between:

- Mobile pin: `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`
- Private Core main observed: `d824c4d998a00c53701c7e2a1ccff23fc8398f8c`

reports:

- 250 commits ahead
- 145 changed files
- 266 commits in the ahead/behind comparison result

The current private Core main includes a larger Agent Runtime, backup/restore, file storage, archive, memory scope and UI direction.

**Impact**

Mobile behavior is intentionally pinned to an older reviewed slice, but the repository docs and maintainers can accidentally assume private Core main equals the vendored implementation. Blind vendor synchronization could change migrations, dependencies, model behavior, provider routing or license dependencies.

**Remediation**

1. Keep the pin and source manifest until a feature-specific vendor-sync branch is created.
2. Inspect the 145-file diff by subsystem, migration, model, service and dependency.
3. Re-check the Alembic graph before any migration import.
4. Add a vendor-sync report listing exact added/removed/changed files and hashes.
5. Migrate only required behavior and add independent Android upgrade/concurrency/provider tests.
6. Do not silently replace `RHM_CORE_SOURCE_SHA`.

### AUD-MOB-003 — P1: API contract documentation marks implemented routes as proposed

**Evidence**

`docs/API_CONTRACT.md` marks Project context, Project update, Task update/delete, Activity and local Files/Agents as proposed in places, while `rhm_android_server.py` contains implementation routes and tests cover many of them.

**Impact**

Developers and users cannot reliably determine whether an endpoint is shipped, hidden or planned. It also increases the chance of duplicate or conflicting implementation.

**Remediation**

1. Replace branch/proposal wording with three stable states: implemented in Android, hidden/deferred, or planned.
2. Generate route status directly from tests or maintain a machine-readable contract.
3. Update `docs/ARCHITECTURE.md`, `docs/API_CONTRACT.md`, `docs/STATUS.md`, and `README.md` together.
4. Remove stale “historical-only” status from routes whose implementation is actually present.

### AUD-MOB-004 — P1: legacy Termux/runtime implementation remains repository-visible

**Evidence**

The templates include:

- `RhmTermuxRuntimeController`
- `RhmRuntimeService`
- `RhmBootReceiver`
- legacy pairing text and Termux start/recovery actions

The accepted manifest and architecture do not register this service or boot receiver, and the target flow uses Chaquopy instead.

**Impact**

The codebase can be misread as supported architecture, can preserve stale 8000 behavior, and can make future changes accidentally re-enable legacy deployment surfaces. It also creates two competing lifecycle models.

**Remediation**

1. Move legacy Termux artifacts under a clearly named `legacy/` or `archive/` boundary.
2. Remove runtime-branch references from active UI and active navigation.
3. Add a CI guard that prevents Termux/boot service/8000 artifacts from entering the generated Android host.
4. Preserve historical files only if a separately supported legacy build requires them.

### AUD-MOB-005 — P1: Flutter and Android validation is not observable in this environment

**Evidence**

Flutter and Dart executables are absent from this environment. Therefore widget tests, static analysis, generated Android project preparation and an ARM64 APK build could not be run locally.

**Impact**

Theme API compatibility, generated Android resources, Kotlin compilation and full UI behavior remain unverified in this worktree. GitHub Actions on the existing PR state is `action_required` and has no successful check on the latest design commit.

**Remediation**

1. Run Flutter tests and analysis on every UI PR.
2. Prepare the generated Android project and run the Kotlin unit-test/ARM64 Debug build.
3. Verify the PR's exact head, not a previous commit.
4. Do not mark visual or Android build acceptance complete until artifacts and logs are observed.

### AUD-MOB-006 — P2: the FastAPI adapter is a large route monolith

**Evidence**

`rhm_android_server.py` contains approximately 1,100 lines of route and application setup plus backup/restore and provider configuration. It owns Pydantic DTOs, authentication, route definitions, streaming, file operations, Agent routes and system restore logic.

**Impact**

Changes in unrelated areas have high review and regression risk. Route-level behavior is harder to isolate and reuse.

**Remediation**

1. Split routes into scoped routers: health/runtime, workspace, conversations/chat, memories, providers, files, Agent and activity.
2. Keep shared security dependencies and app-state access centralized.
3. Move Pydantic DTO definitions into a small Android adapter schemas module.
4. Preserve loopback/Bearer middleware and aliases in integration tests.

### AUD-MOB-007 — P2: streaming behavior needs stronger browser/device cancellation evidence

**Evidence**

The server polls `request.is_disconnected()` every 50 ms and uses a one-worker executor, cancellation state and a bounded shutdown wait. Socket teardown and provider category preservation now have Python regressions.

**Impact**

This is a good automated baseline, but process death, Android lifecycle pause, client transport close and provider socket close may still expose races or duplicate assistant persistence.

**Remediation**

1. Add a deterministic disconnect matrix: immediately, during first delta, after partial delta, during persistence and after completion.
2. Verify exactly one user/assistant turn survives same-request retry and process recovery.
3. Run the matrix on a physical device with network loss and app backgrounding.

### AUD-MOB-008 — P2: UI/system state still depends on several fallback and legacy surfaces

**Evidence**

The Flutter app contains remote-device pairing, legacy master token, worker refresh sessions, server updates and notifications even though the accepted target is embedded Android-only. Active navigation guards many unsupported features, but stale paths and text remain.

**Impact**

Higher maintenance surface, ambiguous UX states and increased accidental exposure to legacy remote-server behavior.

**Remediation**

1. Separate embedded and legacy client feature modules behind explicit compile-time or runtime capability flags.
2. Remove unsupported fields from the active embedded settings.
3. Keep only loopback 8765 in embedded mode.
4. Make hidden/deferred modules impossible to accidentally reach.

### AUD-MOB-009 — P2: visual acceptance and accessibility are not yet proven

**Evidence**

The central theme is improved, and tests assert theme contrast and component consistency. There are no observed screenshots or RTL/LTR/narrow-device results in this environment.

**Impact**

The design can still fail with Arabic text expansion, long model names, keyboard overlap, TalkBack, large text or tablet/landscape layouts.

**Remediation**

1. Run widget tests for settings, chat, projects, tasks, memory and dialogs.
2. Test 320 dp width, long Arabic content, keyboard-open state, landscape and system text scaling.
3. Verify TalkBack focus order and 48 dp touch targets.
4. Capture deterministic screenshots only from a real build or test environment.

### AUD-MOB-010 — P2: Core pin and migration graph need periodic conformance checks

**Evidence**

The source pin is stable and Android migration head is `0010_android_conversation_turn_leases`. Independent branch upgrade coverage and backup revision checks exist.

**Impact**

The graph can regress when vendored source or migration files change. Current tests cover host behavior but cannot prove ARM64 packaging or all target-device upgrades.

**Remediation**

1. On every vendor-sync, run migration upgrades from both supported branch heads to the Android target.
2. Seed and preserve Memory, Conversation and ConversationMessage rows, foreign keys and content.
3. Reject empty, unsupported and multi-head `alembic_version` state.
4. Test backup/restore at previous and current revisions on the target phone.

## 5. Security evaluation

Positive controls:

- Loopback-only listener and Host/peer validation
- Bearer authentication on application routes
- Android secure storage for provider credentials
- Provider keys excluded from FastAPI JSON, SQLite and backup artifacts
- Custom provider HTTPS, public DNS validation and IP pinning
- Redirect and environment-proxy disablement for custom providers
- Safe provider error categories without raw provider payloads
- Explicit destructive confirmations for deletes and restore
- AES-GCM backup encryption and passphrase validation
- Signed update manifest, package/platform/ABI/hash and signer-lineage checks

Remaining security gates:

- Live credential and invalid/revoked-key behavior
- Third-party custom provider endpoint review
- Physical process-loss and restore-key behavior
- Updater signing continuity and production package ID acceptance
- Android/WebView-style or external intent surface review after future MCP/device features
- Independent review of Future MCP/egrress policy; the current mitigation does not imply universal network controls

## 6. Documentation and maintainability evaluation

The repository has unusually extensive documentation, but several documents encode historical snapshots and can become stale. The audit found:

- Contradictory server ports (`8000`, `8765`) across UI, templates and docs
- Dated audit and status documents that are not clearly marked as superseded
- “Proposed” labels for routes that are implemented
- README/STATUS historical commit references that coexist with newer branch commits
- Legacy and target architecture described in adjacent files without a clear archive boundary
- Private Core main drift is not linked to a vendoring decision

Recommended document hierarchy:

1. `ARCHITECTURE.md` — current accepted architecture only
2. `STATUS.md` — latest verified evidence and physical/unverified gates
3. `API_CONTRACT.md` — route implementation matrix
4. `ROADMAP.md` — future work with no migration or architecture assumptions
5. `DESIGN.md` — app visual contract
6. Historical audit reports — immutable snapshots clearly labeled as superseded

## 7. Prioritized remediation roadmap

### Phase 1 — Correctness and truthfulness

1. Consolidate server port 8765 for the embedded Android path.
2. Remove or archive active Termux/8000/legacy pairing UI.
3. Update the API contract, README and architecture docs to match current routes.
4. Update status snapshots with current branch/head evidence.
5. Replace outdated test/CI claims if exact head or run evidence is absent.

### Phase 2 — Core vendor decision

1. Produce a subsystem-by-subsystem private Core diff report.
2. Decide whether to pin a newer reviewed Core commit or retain the current pin.
3. If retained, document why no vendor sync is performed.
4. If migrated, apply migrations selectively and update source hashes/manifests.

### Phase 3 — Automated stability

1. Add Flutter UI tests for the changed theme and all major screens.
2. Add full chat disconnect/retry/process-death regressions.
3. Split the FastAPI route monolith.
4. Add an exact-head CI status marker to PR descriptions.
5. Add core/vendor conformance checks to CI.

### Phase 4 — Physical and release acceptance

1. Device cold start, stop, restart and process death
2. Simultaneous chat turns and provider cancellation
3. Real Gemini/OpenAI/DeepSeek credentials and safe failure categories
4. Backup/restore, wrong passphrase, tampering and interrupted restore
5. Voice permissions and offline-disclosure device behavior
6. Update-in-place with original production signing identity
7. Final screenshot/accessibility matrix for target phone sizes

## 8. Validation observed

The following commands/results were observed during this audit:

- Python integration suite: 119 tests passed.
- Pinned Ruff Android-owned check: passed.
- Pinned Ruff vendored Core undefined-name check: passed.
- Core source verification: passed for `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`.
- `git diff --check`: passed.
- Test-generated Python bytecode caches: removed.
- Flutter/Dart: unavailable in this environment.
- Flutter tests/analyze, Kotlin tests and ARM64 APK build: not observed in this environment.
- Live provider calls: not observed.
- Physical Android device acceptance: not observed.
- Production signing/update-in-place: not observed.

## 9. Final conclusion

RHM Mobile has a credible, security-conscious architecture and extensive automated coverage. The code is already beyond a single-screen prototype and has clear boundaries around provider credentials, loopback networking, migrations and Core adaptation.

The next work should prioritize repository truth and integration correctness: one server port, one target architecture, one API contract, and an explicit vendor-sync decision for private Core. UI quality work should then be verified on real Android layouts, and release work should remain blocked until physical-device, live-provider, backup/restore and production-signing gates are observed.
