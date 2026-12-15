# Kotlin Native Runtime — Milestone 2: Service Registry

**Status:** implementation pushed; CI verification pending.  
**Branch:** `feature/kotlin-runtime-service-registry`  
**Base:** `feature/kotlin-runtime-host-v1`

## Delivered

- Added a platform-neutral Kotlin service contract with explicit start/stop operations.
- Added a deterministic registry: services start in registration order and stop in reverse order.
- Added rollback when a service fails during startup.
- Added duplicate/invalid service-ID validation.
- Added safe failure reporting: exception class only; exception messages are never exposed through diagnostics.
- Exposed the registered-service count and service snapshots through the existing versioned native runtime diagnostics channel.
- Added JVM unit tests for ordering, rollback, duplicate IDs, and idempotent repeated startup.
- Added a CI step to execute `:app:testDebugUnitTest`.

## Deliberate boundaries

- No production service is registered yet. The registry reports an empty service list until a service is integrated and tested.
- This milestone does not claim Core, storage, AI providers, agents, or MCP integration.
- No service is automatically started by this change; existing Termux compatibility behavior remains unchanged.
- No PostgreSQL schema, existing database, Termux runtime, signing keys, or user data are modified.
- Android lifecycle policy and foreground-service behavior remain a separate milestone.

## Verification gates

- [ ] Kotlin JVM unit tests pass.
- [ ] Flutter tests and static analysis pass.
- [ ] Android ARM64 debug APK builds.
- [ ] Device smoke test confirms the current host diagnostics remain operational.
- [ ] Review confirms no secrets or exception messages are exposed.

## Next slice

Implement one deliberately small local Android service behind this registry, selected after the shared Core/storage boundary is mapped. Do not bind the registry directly to PostgreSQL, Termux, or a long-running background service.
