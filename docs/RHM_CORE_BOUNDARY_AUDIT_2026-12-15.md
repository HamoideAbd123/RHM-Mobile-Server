# RHM Core Boundary Audit — Android Kotlin Runtime (2026-12-15)

**Status:** source audit completed; no Core code or database was changed.  
**Mobile branch:** `feature/kotlin-runtime-service-registry`  
**Core repository inspected:** `HamoideAbd123/rhm-personal-ai-core`, branch `main`.

## 1. Verified current architecture

The existing RHM Core is a Python 3.11+ modular monolith:

- FastAPI is the HTTP/API boundary.
- SQLAlchemy owns persistence sessions and ORM models.
- PostgreSQL is the configured source of truth; Alembic owns schema evolution.
- Pydantic validates API request/response contracts.
- `ChatService` owns conversation orchestration, history limits, project scope, idempotency and database writes.
- `ModelRouter` selects providers and models; `provider_registry` discovers configured providers/models.
- `providers.py` contains provider adapters for Ollama and OpenAI-compatible cloud endpoints.
- MCP server/client integration is mounted behind the existing API security boundary.

This is not a thin HTTP wrapper that can be mechanically moved into an Android activity. Chat and memory operations are coupled to SQLAlchemy sessions, ORM models, transactions, audit events and PostgreSQL schema.

## 2. Current mobile boundary

The Flutter app already has a Dart `RhmApiClient` with:
- URL validation (currently loopback-only for the local mobile Core).
- Bearer authentication and refresh-token rotation.
- bounded HTTP and streaming timeouts.
- redirect rejection and sanitized user-facing errors.

The native Kotlin host currently provides Android host diagnostics and the existing Termux compatibility manager. It is not yet a Core implementation. The legacy Android `RhmRuntimeService` is an Android foreground `Service`; it must not be confused with the platform-neutral managed-service contract in the new registry.

**Boundary decision:** Flutter remains the presentation/API client. Kotlin owns Android lifecycle, native runtime and future Android-local services. Core domain behavior must not be duplicated inside Flutter widgets or Android activities.

## 3. Important existing Core contracts

| Area | Existing source | Contract / dependency |
|---|---|---|
| Health | `GET /health`, `GET /mobile/health` | Local health and device health are distinct; health success does not prove DB/provider readiness. |
| Providers | `GET /providers` | Provider status/catalog is derived from configured server-side providers. |
| Chat | `POST /chat`, `POST /conversations/{id}/messages` | `ChatService`, SQLAlchemy session, conversation/message ORM, router, provider adapters and audit events. |
| Streaming | `POST /conversations/{id}/messages/stream` | Streaming response; preserve bounded timeouts, disconnect handling and message persistence semantics. |
| Device pairing | `/mobile/pairing/*`, `/mobile/auth/refresh` | Device identity and token lifecycle are separate from the local master API token. |
| Memory/projects/tasks | `/memories`, `/projects`, `/tasks` | Database-backed domain services and versioned schema. |
| MCP | `/mcp`, `/mcp-client` | Separate host/server integration behind API auth and tool policy. |

The mobile API currently rejects non-loopback base URLs. Remote trusted-device access is a distinct TLS/device-auth path in Core; do not simply relax the mobile URL validator to accept arbitrary hosts.

## 4. Kotlin migration rules

1. Do not rewrite the entire Python Core in one pass.
2. Do not embed Python/Chaquopy as a permanent Android dependency.
3. Do not make Kotlin call SQL tables directly or duplicate SQLAlchemy schema assumptions.
4. Keep PostgreSQL and the current Core as-is until an explicit data portability/migration milestone is approved.
5. Any Kotlin persistence implementation must first define a repository/domain contract, schema versioning, migrations, backup/restore, integrity and import/export tests. SQLite/Room is a candidate, not an approved replacement for the existing PostgreSQL source of truth.
6. Preserve API semantics: auth, idempotency, conversation scope, streaming, error categories, audit and provider-selection policy.
7. Use contract fixtures and cross-implementation tests when a Python service is reimplemented in Kotlin.
8. Android lifecycle services must obey Android foreground/background restrictions; a generic registry is not permission to run a permanent background process.

## 5. Provider Gateway boundary

The current provider layer is a relatively isolated candidate for a future Kotlin implementation:
- `LLMProvider` contract: streaming and non-streaming chat.
- `ChatMessage` and `LLMResponse` are simple transport/domain records.
- `ProviderError` normalizes timeout, network, authentication, rate-limit and provider failures.
- Provider adapters use HTTP clients and configuration; they do not directly require SQLAlchemy.
- Router policy and provider discovery currently live in Python and are consumed by ChatService.

A Kotlin implementation must use a provider-neutral interface and preserve normalized errors, bounded timeouts, streaming, redirect policy, model IDs, capability declarations and explicit fallback consent. Provider secrets must be stored with Android Keystore-backed secure storage and never exposed to Flutter diagnostics, logs, crash reports or source control.

**Policy discrepancy to resolve before porting:** Core README/config currently documents the default priority as `ollama,gemini,deepseek,openai`; a separate product decision recorded in project planning lists Gemini, OpenAI, DeepSeek, then local Ollama. Do not silently change either policy. The intended precedence must be reconciled in a dedicated routing-policy decision.

## 6. Recommended first native domain slice

**Candidate: Kotlin Provider Gateway contract + provider-neutral error/capability model**, not a full chat engine.

Why:
- It has a narrower boundary than ChatService.
- It avoids premature database/ORM migration.
- It establishes the Kotlin service registration and lifecycle path with a meaningful domain module.
- It can be validated with deterministic mocked HTTP fixtures before any provider key or live request is used.

Do not register a production provider service until its contract tests pass. Do not add real provider credentials to the repository or CI. Live provider calls are not part of CI.

### Acceptance gates for that slice

- Kotlin provider-neutral request/response/capability contracts.
- Normalized safe errors and cancellation/timeout semantics.
- Streaming contract tests, malformed response tests and redirect rejection.
- Mocked adapters only in CI; no network or paid API calls.
- Secret-store interface defined separately from provider adapter code.
- Routing priority and cloud fallback require explicit policy alignment.
- Runtime registry integration remains opt-in and does not start network work during application startup.
- Existing Python Core and Flutter API behavior remain unchanged.

## 7. Explicit non-goals for this audit

- No Core rewrite or Core PR.
- No database migration, schema change, data copy or PostgreSQL operation.
- No change to Termux compatibility behavior.
- No automatic provider fallback change.
- No provider keys or signing secrets added.
- No claim that RHM is already standalone.

## Sources inspected

- Core `README.md`, `AGENTS.md`, `pyproject.toml`.
- `rhm/api/main.py`, `rhm/api/boundary.py`.
- `rhm/core/chat.py`, `rhm/core/providers.py`, `rhm/core/provider_registry.py`, `rhm/core/router.py`.
- `rhm/db/session.py`, `rhm/models/conversation.py`.
- `docs/architecture/RHM_LOCAL_STORAGE_AND_SYNC.md`.
