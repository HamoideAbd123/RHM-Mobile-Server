---
name: rhm-memory-system
description: Implement and maintain RHM long-term memory APIs, persistence, search, scope, deduplication, and audit behavior.
---

# RHM Memory System

Use for Memory models, Core memory service integration, API endpoints, Flutter memory workflows, and tests.

## Ownership and behavior
- Reuse the pinned Core Memory service and models; do not create a second memory implementation in FastAPI routes or Flutter.
- Preserve Core validation, deduplication, update semantics, search behavior, project scope, and audit behavior.
- Persist through the app-private SQLite database and established Android adapter.
- Enforce authentication on every Memory endpoint.
- Do not leak private memory contents into logs, diagnostics, analytics, or error messages.

## API safety
- Bound request sizes, result limits, and search query lengths.
- Validate project ownership/scope before accessing project-scoped memories.
- Deletion remains an explicit destructive action with confirmation at the API boundary. Do not weaken the existing confirmation requirement without a reviewed API change.
- Return stable, safe errors; do not expose internal exceptions or database details.

## Testing requirements
Cover create, get, list, search, update, delete, deduplication, invalid input, unknown project, cross-project access, unauthenticated access, and deletion confirmation. Test persistence across runtime/database reinitialization.
When contracts change, update Python tests, Flutter DTO/client code, UI behavior, and API documentation together.
