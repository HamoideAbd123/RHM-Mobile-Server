---
name: rhm-core-integration
description: Safely integrate existing RHM Core Python services into the Android-hosted backend without rebuilding or destabilizing Core.
---

# RHM Core Integration

Use when porting, vendoring, adapting, or calling modules from the private RHM Core repository.

## Source-of-truth rules
- RHM Core remains the source of truth for domain models, business rules, and service behavior.
- Do not rebuild Core from scratch and do not modify the separate Core repository as part of Android work.
- Pin the exact Core commit used by the Android source slice and record it in the source marker/documentation.
- Verify vendored file hashes and required-file manifests whenever the pin changes.
- Keep Android adaptations narrow, documented, and tested.

## Import boundaries
- Do not import the full Core API entry point merely to expose a small Android route; it may load unrelated MCP, updater, supervisor, frontend, or pairing code.
- Import only required models/services and minimal dependencies.
- Avoid global Core database/session initialization when it assumes PostgreSQL. Use the isolated Android SQLite engine/session factory.
- Preserve Core validation, authorization, project scope, idempotency, and audit semantics.

## Dependency discipline
- Check every dependency for Android ARM64/Python compatibility.
- Disable Ollama, local model discovery, and local inference in Android configuration.
- Do not copy secrets, private config, or environment files into the mobile repository or APK.

## Change process
1. Identify the Core service and transitive imports.
2. Identify the minimal models, migrations, schemas, and utilities.
3. Pin and document source commit and file hashes.
4. Implement a narrow adapter at the Android boundary.
5. Add behavior-parity and API-level tests.
6. Document intentional differences and update the roadmap.

Never merge PR #16 or change main without explicit user approval.
