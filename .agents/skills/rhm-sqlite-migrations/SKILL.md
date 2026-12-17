---
name: rhm-sqlite-migrations
description: Design, implement, and validate SQLite persistence and Alembic migrations for the RHM Android runtime.
---

# RHM SQLite Migrations

Use for SQLite schema, SQLAlchemy models, Alembic revisions, database initialization, and persistence tests.

## Non-negotiable decisions
- SQLite is the Android runtime database, stored in app-private storage.
- Verify foreign keys, busy timeout, WAL mode, and synchronous policy in the existing database bootstrap.
- Do not introduce PostgreSQL as an Android runtime dependency.
- Never upgrade to Alembic head blindly.

## Migration discipline
1. Read the live revision graph and inspect every parent before choosing an upgrade target.
2. Known history has parallel branches: 0002_memory_quality and 0002_conversations_preferences are sibling children of 0001_initial. A device branch also participates in a later merge. Re-check the live graph; do not assume linear history.
3. Apply only revisions required by the feature. Memory-only work may target 0002_memory_quality. Conversations requires deliberate reconciliation of its branch and dependencies.
4. Do not include unrelated device-session/pairing migrations just to reach a later revision.
5. Keep vendored migrations aligned with the pinned Core source; document any Android-specific adaptation.
6. Test fresh creation, upgrades from supported revisions, repeated initialization, and unsupported-revision behavior.

## SQLite correctness
- SQLite does not provide PostgreSQL-style row-level SELECT FOR UPDATE semantics. Add explicit per-conversation/request serialization where required.
- Check foreign keys, uniqueness, transactions, JSON representation, and concurrent writes.
- Avoid PostgreSQL-only SQL, extensions, types, and assumptions.
- Preserve Core ownership, project scope, validation, and audit semantics.

## Validation
Run host Python integration tests against temporary SQLite databases. Include migration-graph, CRUD, scope, and concurrency tests. If migration assets are packaged into Android, verify the generated host includes them and build the ARM64 debug APK.
