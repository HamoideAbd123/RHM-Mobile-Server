# Android local FastAPI and Core integration

**Status:** Embedded Android integration baseline on `main`; not yet physical-device accepted.  
**Main baseline:** `60220bf99bf23b5b03d888ee6f057dac57c16e84`  
**API parity follow-up:** [PR #21](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/21), open and not merged.  
**Core source pin:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`

## Purpose

The active Android flow hosts FastAPI/Uvicorn through Kotlin/Chaquopy, binds only to `127.0.0.1:8765`, and uses a SQLite file under Android app-private storage. The embedded service exposes authenticated Core Projects, Tasks and Memory operations, persistent Conversations/history, Core ChatService message generation and streaming, and cloud-provider discovery. The Flutter app also includes dynamic provider setup and a dedicated app-update interface.

The normal Core `rhm/api/main.py` and `rhm/db/session.py` are not imported. The Android adapter owns its SQLite engine/session factory. The separate Core repository is not changed.

## Current integration status

- Projects and Tasks list/create are present on current main.
- Authenticated project context and task PATCH, including SQLite persistence and a Core audit record, are proposed in PR #21; do not expect them in an installed main build until the PR is reviewed, merged and released.
- Memory CRUD/search, Conversation CRUD/history, idempotency, SSE chat and built-in/dynamic cloud provider configuration are present in the merged integration.
- Android automatic app-update settings and the signed release workflow are merged, but there is no usable stable release asset yet.
- Agent, Audit browsing, Devices administration, Notifications, MCP and Python/Next.js server-update modules are intentionally excluded from embedded mode.

## Architecture and security invariants

- FastAPI binds to `127.0.0.1:8765`; never expose it on LAN/public interfaces.
- Every application route requires the per-process Bearer token; peer and Host checks remain active.
- SQLite remains app-private; foreign keys, busy timeout, WAL and synchronous policy are configured by the adapter.
- Provider credentials pass through Android secure storage and a private MethodChannel; never put them in SQLite, responses, diagnostics or logs.
- Keep the pinned Core hash and migration graph in sync. Never upgrade to Alembic `head` blindly or import unrelated migration branches.
- Dynamic custom provider DNS answers are checked but not yet pinned at the request transport; DNS-rebinding resistance remains a security task.
- Debug and production app IDs/signatures differ. Do not claim data transfer from the debug app to production automatically.
- The Android package installer requires user confirmation.

## Validation gates

CI uses mocked providers and disposable SQLite files. PR #19 passed Flutter analysis/tests, Kotlin runtime tests and ARM64 debug packaging. PR #21 adds API integration tests and mounted checks for provider dialog flows; validate the latest CI on its current head before merging. Physical-device testing is required for runtime startup, project/task/Memory/conversation/chat flows, SQLite persistence after process restart, real provider requests, notifications and signed data-preserving update installation.
