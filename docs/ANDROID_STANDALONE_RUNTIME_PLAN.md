> **HISTORICAL ARCHITECTURE PLAN — IMPLEMENTATION HAS ADVANCED.**  
> This plan was written on 2026-12-15, before the in-app Chaquopy runtime, FastAPI/SQLite integration and ARM64 CI were implemented. Its statements that the Android app is still a Termux client or that Chaquopy is only a future proof of concept are superseded. The active target is Flutter + Kotlin + embedded Chaquopy CPython + FastAPI on 127.0.0.1 + app-private SQLite/files + cloud inference; no Termux/PRoot/PostgreSQL dependency or always-on daemon. Keep the remaining physical-device acceptance items tracked in [STATUS.md](STATUS.md) and [ROADMAP.md](ROADMAP.md). This document remains as the original design history, not an implementation checklist.

---

# Standalone Android Runtime — Architecture Decision and Proof of Concept

**Status:** Approved direction; implementation not yet validated  
**Decision date:** 2026-12-15  
**Working branch:** `feature/standalone-android-runtime-poc`  
**Scope:** Mobile repository only. The private Core repository remains authoritative for backend source.

## 1. Accepted architecture decision

RHM will use independent local runtimes:

- **Android:** RHM can operate on the phone without Termux or Debian being installed. Its data is local to the phone.
- **Desktop:** RHM runs its own local runtime and data store on the computer.
- **Synchronization:** device-to-device synchronization is optional, explicit, authenticated, encrypted in transit, conflict-aware, and disabled until separately implemented and reviewed.
- **Shared application core:** Android and desktop should reuse the same backend domain/application services and API contracts where technically feasible. Platform-specific runtime hosts and storage adapters provide OS/database integration.

Neither device is the mandatory primary server. Losing connectivity to the other device must not prevent local use.

## 2. Important boundary

The Flutter app is currently a client for the private FastAPI service. The current Android integration invokes a Termux-managed supervisor. That is a transitional development/runtime path, not the final standalone architecture.

The target Android application must package and own its compatible runtime and start it through an Android-native lifecycle manager. It must not silently depend on Termux, PRoot, a laptop, or an always-available remote service.

A standalone application does not imply that every AI model runs locally. Model inference remains behind provider adapters: a phone may use an explicitly configured remote provider, a reachable local Ollama host, or a future supported on-device model. Local data and core application services must remain useful independently of remote inference.

## 3. Proposed target layout

```text
RHM shared backend source (private Core repository)
  ├── domain and application services
  ├── API contracts / DTOs
  ├── agent, MCP, memory, projects, tasks and policy services
  ├── storage interfaces
  └── provider interfaces
          │
          ├── Android host (this repository)
          │     Flutter UI
          │       ↕ platform channel
          │     Kotlin Runtime Host / lifecycle manager
          │       ↕ embedded Python runtime
          │     shared backend package
          │       ↕ Android storage adapter
          │     app-private local database and files
          │
          └── Desktop host (future desktop target)
                desktop UI
                  ↕ local runtime host
                shared backend package
                  ↕ desktop storage adapter
                local database and files

Optional device sync: explicit sync service between independently operating devices.
AI inference: separate provider adapter; not coupled to storage or runtime packaging.
```

## 4. Runtime technology assessment

The first Android proof of concept will evaluate **Chaquopy** as the embedded Python host because the existing UI is Flutter and its Android project is generated through Gradle. This is a candidate, not a final selection.

The proof of concept must demonstrate:
1. Flutter can call Kotlin and Kotlin can initialize the embedded Python runtime.
2. Python imports a minimal, isolated RHM backend package and starts a local health endpoint or equivalent in-process service.
3. The app can stop/restart the runtime cleanly and report startup failures.
4. The runtime works on ARM64 and the project's minimum supported Android API.
5. The APK size, cold-start time, memory use and background behavior are measured on the target Huawei Android 10 device.
6. The implementation does not require Termux/PRoot or an external shell.

Do not bundle PostgreSQL or Ollama in the first Android milestone. Do not assume that the current Psycopg binary wheel, Uvicorn extras, native extensions, or every Python dependency can run on Android. Each dependency must be checked against Android ABI support and the chosen embedded runtime.

## 5. Initial Core compatibility findings

The private Core repository currently declares Python >=3.11 and these direct runtime dependencies:

- FastAPI and Uvicorn (including the standard extras)
- SQLAlchemy and Psycopg binary
- Alembic
- Pydantic and Pydantic Settings
- Typer and Rich
- HTTPX
- Cryptography
- MCP SDK

The pinned lock also includes native or platform-sensitive transitive packages such as Psycopg binary, cffi/cryptography, httptools, uvloop and watchfiles. These are **not presumed Android-compatible**.

The Core currently documents PostgreSQL as its source of truth. Android must not silently replace or migrate the user's existing PostgreSQL database. An Android-local database adapter (potentially SQLite) is only a proposal until the code audit proves the required SQLAlchemy behavior, migration strategy, query compatibility, and data export/import semantics.

### Compatibility audit still required

- Enumerate imports and runtime paths that assume PostgreSQL or Psycopg.
- Identify direct use of OS processes, signals, filesystem paths, Unix sockets, shell commands, and server reload/watch features.
- Separate backend application services from CLI, web server, desktop-only and operational modules.
- Verify FastAPI/ASGI server options and whether an in-process ASGI transport or embedded loopback server is more reliable.
- Audit MCP transport and subprocess assumptions; unsupported transports must be disabled on Android, not emulated unsafely.
- Audit cryptography/native wheels for ARM64 Android.
- Inventory file paths, permissions, encryption-at-rest, backups and database migrations.
- Define an explicit dependency allowlist for the Android package.

## 6. Data and migration safety

- Android data is stored under the app's private storage area.
- Desktop data remains local to the desktop.
- No device may overwrite another device's local database as part of synchronization.
- Sync must use stable object IDs, per-device identity, version/vector metadata, conflict detection, retry-safe operations and explicit deletion/tombstone semantics.
- Credentials and encryption keys must use platform secure storage/keystore facilities.
- Existing PostgreSQL data remains untouched throughout the Android proof of concept.
- No schema migration or destructive database command is allowed as part of this mobile-host milestone.

## 7. Delivery sequence and gates

### Phase A — Compatibility audit
Produce a dependency/platform matrix against the real private Core source and identify the smallest importable application-service slice. No runtime migration or database changes.

### Phase B — Embedded-runtime spike
Create an isolated Android-only sample under this repository. Prove Kotlin-to-Python startup and health reporting on ARM64. Measure APK size, startup, memory, stop/restart and Android 10 compatibility.

### Phase C — Storage abstraction
Only after Phase B passes, isolate repository/database operations behind interfaces. Keep PostgreSQL behavior unchanged for desktop/current runtime. Prototype Android-local storage with separate test data and migration tests.

### Phase D — Backend vertical slice
Package one low-risk vertical slice (health, settings/device identity, then a read-only domain operation) using the shared application services. Add parity tests against the existing Core implementation.

### Phase E — Incremental feature enablement
Add features by dependency group. MCP subprocess transports, agent sandboxes, voice/native integrations and local model runtimes require their own platform-specific acceptance gates.

### Phase F — Optional sync
Design and implement sync only after each device is independently reliable. Sync is not a prerequisite for standalone operation.

## 8. Acceptance criteria before replacing Termux

The standalone runtime is not considered complete until all of the following are evidenced:

- Fresh installation works without Termux or Debian.
- App startup starts the local backend and reports authenticated readiness.
- App close/reopen and process death recover without corrupting local data.
- Android 10 ARM64 device acceptance passes; newer Android background/foreground-service behavior is separately tested.
- Core features selected for mobile pass parity and regression tests.
- Local database backup/restore and app upgrade migrations pass.
- No API tokens, provider secrets, signing keys or database credentials are embedded in the APK.
- APK size, startup latency, idle/peak memory and battery impact are measured and accepted.
- Existing Termux runtime and PostgreSQL data remain available as rollback until the new runtime has passed an extended acceptance period.

## 9. Current blockers and verified facts

- PR #10 remains open and unmerged. It is a transitional Termux-on-app-launch change.
- Latest observed PR #10 workflow run #49518394633: Flutter tests passed and static analysis passed; ARM64 APK build failed while resolving Android Gradle Plugin `com.android.application:9.3.1`. This is a separate CI/build blocker and must be resolved before claiming a usable test APK.
- The Android Gradle host is generated by `scripts/prepare_android_project.sh`; the checked-in repository stores templates rather than a complete generated Gradle project.
- No embedded Python runtime, Android storage adapter, standalone backend, or device-sync implementation is claimed to exist yet.

## 10. Next exact engineering action

Complete Phase A by auditing the private Core dependency/import/runtime assumptions and producing a compatibility matrix. Then implement only the smallest Chaquopy ARM64 startup spike in this mobile repository. Do not change Core's production runtime, PostgreSQL schema, existing Termux supervisor, PR #10, or `main` as part of that spike.


## 11. Core audit — first pass (2026-12-15)

The Core repository was inspected read-only on `main`. This is a source-level audit, not an Android build or device test.

### Architecture decision reconciliation

The Core decision log contains ADR-0010 (2026-11-04), which treated Termux/PRoot as the primary phone runtime and PostgreSQL as the durable source of truth. The user's 2026-12-15 decision recorded in this mobile plan supersedes the **phone-runtime choice** in ADR-0010 for the future mobile target: Android and desktop must each operate independently, with optional sync. It does not authorize replacing the current PostgreSQL runtime or migrating existing data.

Core ADR-0012 (2026-12-14) already accepts storage contracts and replaceable adapters as a direction for database-independent backend work. That is aligned with this plan. The Core ADR log should be reconciled in a separate Core change after the mobile proof of concept establishes feasibility; this mobile branch does not modify Core.

### Observed coupling points

| Area | Source evidence | Android implication |
|---|---|---|
| Database initialization | `rhm/db/session.py` creates a SQLAlchemy engine at module import from `settings.database_url`; default is PostgreSQL/Psycopg. | The current API import graph is coupled to database setup. An Android-local store cannot be achieved by merely changing the URL. |
| API import graph | `rhm/api/main.py` imports `get_db`, ORM models, MCP server, frontend runtime and server-update modules at module import. | The current API app is not yet a minimal mobile application slice. Runtime composition must be separated from platform-specific routes/services. |
| MCP | `rhm/mcp/server.py` imports `SessionLocal`; MCP server lifespan is started by the FastAPI app. | MCP server initialization depends on database-backed tools. Android MCP capability needs an explicit supported subset and storage injection. |
| CLI | `rhm/cli.py` imports `SessionLocal` and device/OS-facing modules. | CLI must not be part of the Android packaged runtime. |
| Process supervisor | `rhm/server_supervisor.py` launches Uvicorn with `subprocess.Popen`, installs signal handlers, runs update operations and coordinates Next.js. | This supervisor is desktop/Termux operational code, not an Android embedded runtime host. Kotlin must own Android lifecycle instead. |
| Frontend runtime and updates | `rhm/frontend_runtime.py` and `rhm/server_update.py` use subprocesses, Git and OS process management. | Exclude from the first Android package. App updates remain owned by Android's package/update flow. |
| Database portability | Core has historical SQLite migration/test evidence, but its deployment documentation says SQLite was for disposable development/verification, not a production substitute for PostgreSQL. | SQLite is not approved as the mobile production store yet. It needs a dedicated adapter, migration and backup/restore design, plus parity tests. |

### First-pass dependency disposition

| Dependency group | First-pass disposition |
|---|---|
| FastAPI, Starlette, Pydantic, HTTPX | Candidate for a minimal Android backend slice; package/import and runtime smoke tests required. |
| SQLAlchemy | Candidate only after storage interfaces are isolated; test the selected SQLite adapter and SQL/query behavior separately. |
| Psycopg binary | Exclude from Android profile unless a supported Android ARM64 build is demonstrated; no need for it in a SQLite-only mobile profile. |
| Alembic | Keep out of the first app-start spike. Later migrations must be app-managed, versioned, backup-safe and tested on a separate local test database. |
| Uvicorn standard extras | Do not install the `standard` extra by default on Android. Evaluate a minimal ASGI server/runtime separately; native optional dependencies must not be pulled in implicitly. |
| Cryptography / cffi | Conditional: verify Chaquopy Android ARM64 wheels and all required algorithms before inclusion. |
| MCP SDK | Conditional: begin with in-process HTTP/streamable components only if dependencies work; no stdio/subprocess transport in the Android profile. |
| Typer, Rich | Exclude from Android runtime; CLI-only. |
| uvloop, httptools, watchfiles | Exclude from the first Android profile unless a measured requirement and compatible Android builds are demonstrated. |

### Chaquopy candidate check

The current Chaquopy 17.2 documentation says it can be integrated with Flutter where Gradle configuration and Java/Kotlin calls are available, supports Android ARM64, requires minSdk 24, and supports Android Gradle Plugin versions through 9.5. The app's generated host currently sets minSdk 24, so the documented platform floor is compatible with Android 10 (API 29). This supports a small embedded-interpreter spike, not the compatibility of the full RHM dependency graph.

The latest PR #10 build failure is more specific than a generic APK failure: Gradle could not resolve the plugin marker for `com.android.application:9.3.1` from the configured repositories. The version itself is listed in the Android Gradle Plugin release catalogue; therefore investigate repository/plugin-marker resolution and Gradle logs rather than downgrading versions blindly. Chaquopy 17.2 is documented as compatible with AGP 9.3.1.

### Audit conclusion

A full import of the current `rhm.api.main:app` is not a safe first Android proof of concept because it eagerly imports database, MCP, frontend and update modules. The next implementation should prove embedded Python startup using an isolated probe module and Kotlin host, without importing Core's production API, opening a database, starting Termux, or changing the existing startup behavior. After that succeeds, the Core team can extract a minimal runtime composition boundary under ADR-0012.
