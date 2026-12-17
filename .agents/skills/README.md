# RHM Agent Skills

Project-local instructions for Codex and compatible coding agents. These are not runtime dependencies; do not add them to Flutter pubspec.yaml or Python requirements.

## Installed skills

| Skill | Scope |
|---|---|
| [rhm-android-runtime](rhm-android-runtime/SKILL.md) | Kotlin lifecycle, embedded runtime, loopback server, Flutter host |
| [rhm-sqlite-migrations](rhm-sqlite-migrations/SKILL.md) | SQLite persistence, Alembic graph, migration testing |
| [rhm-core-integration](rhm-core-integration/SKILL.md) | Pinned Core integration and import boundaries |
| [rhm-memory-system](rhm-memory-system/SKILL.md) | Memory service, APIs, scope, search, deletion safety |
| [rhm-conversation-chat](rhm-conversation-chat/SKILL.md) | Conversation history, ChatService, idempotency, streaming |
| [rhm-cloud-providers](rhm-cloud-providers/SKILL.md) | Cloud routing, Android credential security, provider tests |

## Repository guardrails
- Target repository: RHM-Mobile-Server; do not modify the separate Core repository.
- Work on the approved feature branch. Do not merge PR #16 or change main without explicit approval.
- Follow the accepted target architecture: Kotlin Android host + Python Core/FastAPI + app-private SQLite; server binds to 127.0.0.1; cloud providers only.
- Do not reintroduce Termux/PRoot or local AI models into the target architecture.
- Treat historical documentation as potentially stale: inspect current code, source pins, tests, and accepted project decisions.
- Skills are guidance, not permission to perform destructive actions, expose secrets, bypass tests, or make architectural decisions for the user.
