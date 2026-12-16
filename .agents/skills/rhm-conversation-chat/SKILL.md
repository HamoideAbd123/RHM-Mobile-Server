---
name: rhm-conversation-chat
description: Build RHM conversation history and chat execution on Core ChatService with SQLite-safe concurrency, idempotency, and streaming.
---

# RHM Conversation and Chat

Use for conversation storage/history, message APIs, ChatService integration, streaming responses, and Flutter chat wiring.

## Core behavior
- Reuse pinned Core Conversation models and ChatService; do not implement a competing chat engine.
- Preserve ownership, project scope, message ordering, idempotency keys/request UUIDs and hashes, audit behavior, and safe errors.
- Preserve bounded context/history and Memory/context integration.
- Handle streaming disconnects and cancellation without inconsistent partial state.
- Never expose provider credentials, internal prompts, private memory, or stack traces.

## SQLite concurrency
- SQLite does not provide PostgreSQL row-level SELECT FOR UPDATE behavior.
- Add explicit per-conversation serialization where ordering/idempotency require it.
- Keep transactions short; do not hold database locks while waiting on provider/network calls.
- Test duplicate requests, concurrent turns on one conversation, and independent conversations in parallel.

## Migration caution
- Inspect the actual Alembic graph before adding Conversations.
- Known 0002_conversations_preferences is a sibling of 0002_memory_quality. Do not apply head indiscriminately.
- Reconcile only required branches/dependencies after verifying the current graph.
- Do not pull in unrelated device session/pairing migrations.

## API and client integration
- Define stable create/list/delete conversation and paginated message-history contracts.
- Keep Flutter client, DTOs, pagination, loading/error states, and chat UI aligned.
- Preserve loopback-only access and bearer authentication.
- Test ownership, scope, ordering, pagination, idempotency, cancellation, streaming, and safe failures.
