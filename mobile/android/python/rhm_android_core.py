"""Small Android adapter for selected RHM Core services.

This module deliberately does not import rhm.api.main or rhm.db.session.
It owns an app-private SQLite engine and passes scoped SQLAlchemy sessions to
the existing Core service functions.
"""

from __future__ import annotations

from contextlib import contextmanager
import base64
import binascii
from datetime import UTC, datetime
import uuid
from threading import Lock
from pathlib import Path
from typing import Iterator
from urllib.parse import quote

from alembic import command
from alembic.config import Config
from sqlalchemy import and_, create_engine, delete, desc, event, or_, select, text
from sqlalchemy.engine import Engine
from sqlalchemy.orm import Session, sessionmaker

from rhm.config import settings
from rhm.core.audit import record_event
from rhm.core.chat import (
    ChatService,
    ConversationStreamDelta,
    ConversationTurn,
    ConversationTurnInProgress,
)
from rhm.core.providers import StreamCancellation
from rhm.core.context import compile_project_context
from rhm.core.provider_registry import (
    configure_dynamic_providers as register_dynamic_providers,
    discover_providers,
)
from rhm.core.projects import create_project, list_projects
from rhm.core.tasks import create_task, list_tasks
from rhm.models.audit import Event
from rhm.models.conversation import Conversation, ConversationMessage
from rhm.models.project import Project
from rhm.models.task import Task
from rhm.core.memory import (
    add_memory as core_add_memory,
    delete_memory as core_delete_memory,
    get_memory as core_get_memory,
    list_memories as core_list_memories,
    search_memory as core_search_memory,
    update_memory as core_update_memory,
)


ANDROID_SCHEMA_REVISION = "0010_android_conversation_turn_leases"

class AndroidCoreStore:
    """Owns the local SQLite database used by the embedded RHM Core slice."""

    def __init__(self, database_path: str, migrations_path: str) -> None:
        path = Path(database_path).expanduser().resolve()
        path.parent.mkdir(parents=True, exist_ok=True)
        self.database_path = path
        self.migrations_path = Path(migrations_path).expanduser().resolve()
        # SQLAlchemy's four-slash form represents an absolute POSIX path.
        self.database_url = "sqlite:///" + quote(path.as_posix(), safe="/:")
        self.engine: Engine | None = None
        self._session_factory: sessionmaker[Session] | None = None
        self._initialized = False
        self._conversation_locks: dict[uuid.UUID, tuple[Lock, int]] = {}
        self._conversation_locks_guard = Lock()

    def initialize(self) -> None:
        if self._initialized:
            return

        migration_dir = self.migrations_path
        version_file = migration_dir / "versions" / "0001_initial.py"
        required_migrations = (
            "0002_memory_quality.py",
            "0002_conversations_preferences.py",
            "0003_android_conversation_merge.py",
            "0004_conversation_idempotency.py",
            "0005_conversation_project_scope.py",
            "0006_android_agent_foundation.py",
            "0007_android_local_files.py",
            "0008_android_readonly_agent_runtime.py",
            "0009_android_agent_action_authorizations.py",
            "0010_android_conversation_turn_leases.py",
        )
        env_file = migration_dir / "env.py"
        if not version_file.is_file() or not env_file.is_file() or any(
            not (migration_dir / "versions" / name).is_file()
            for name in required_migrations
        ):
            raise RuntimeError("AndroidCoreMigrationMissing")

        config = Config()
        config.set_main_option("script_location", str(migration_dir))
        config.set_main_option("sqlalchemy.url", self.database_url.replace("%", "%%"))
        command.upgrade(config, ANDROID_SCHEMA_REVISION)

        engine = create_engine(
            self.database_url,
            connect_args={"check_same_thread": False, "timeout": 5},
            pool_pre_ping=True,
        )

        @event.listens_for(engine, "connect")
        def configure_sqlite(dbapi_connection, _connection_record) -> None:
            cursor = dbapi_connection.cursor()
            try:
                cursor.execute("PRAGMA foreign_keys=ON")
                cursor.execute("PRAGMA busy_timeout=5000")
                cursor.execute("PRAGMA journal_mode=WAL")
                cursor.execute("PRAGMA synchronous=NORMAL")
            finally:
                cursor.close()

        with engine.connect() as connection:
            connection.execute(text("SELECT 1"))

        self.engine = engine
        self._session_factory = sessionmaker(
            bind=engine,
            autoflush=False,
            autocommit=False,
            expire_on_commit=False,
        )
        self._initialized = True

    @contextmanager
    def session(self) -> Iterator[Session]:
        if self._session_factory is None:
            raise RuntimeError("CoreDatabaseNotInitialized")
        db = self._session_factory()
        try:
            yield db
        finally:
            db.close()

    @property
    def schema_revision(self) -> str:
        if self.engine is None:
            return "uninitialized"
        with self.engine.connect() as connection:
            revisions = connection.execute(
                text("SELECT version_num FROM alembic_version")
            ).scalars().all()
        if len(revisions) != 1 or revisions[0] != ANDROID_SCHEMA_REVISION:
            raise RuntimeError(
                "CoreDatabaseRevisionInvalid: expected exactly one supported Android schema revision"
            )
        return str(revisions[0])

    def create_project(self, name: str, description: str | None = None) -> dict:
        with self.session() as db:
            item = create_project(db, name=name, description=description)
            return {
                "id": str(item.id),
                "name": item.name,
                "description": item.description,
                "status": item.status,
                "created_at": item.created_at.isoformat(),
                "updated_at": item.updated_at.isoformat(),
            }

    def list_projects(self, limit: int = 50) -> list[dict]:
        with self.session() as db:
            return [
                {
                    "id": str(item.id),
                    "name": item.name,
                    "description": item.description,
                    "status": item.status,
                    "created_at": item.created_at.isoformat(),
                    "updated_at": item.updated_at.isoformat(),
                }
                for item in list_projects(db, limit=limit)
            ]

    @staticmethod
    def _encode_page_cursor(created_at: datetime, item_id: uuid.UUID) -> str:
        raw = f"{created_at.isoformat()}|{item_id}"
        return base64.urlsafe_b64encode(raw.encode("utf-8")).decode("ascii").rstrip("=")

    @staticmethod
    def _decode_page_cursor(cursor: str) -> tuple[datetime, uuid.UUID]:
        alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
        if (
            not isinstance(cursor, str)
            or not cursor
            or len(cursor) > 512
            or any(character not in alphabet for character in cursor)
        ):
            raise ValueError("Invalid page cursor")
        try:
            padded = cursor + ("=" * (-len(cursor) % 4))
            encoded = base64.b64decode(
                padded.encode("ascii"),
                altchars=b"-_",
                validate=True,
            )
            raw = encoded.decode("utf-8")
            timestamp, item_id = raw.rsplit("|", 1)
            return datetime.fromisoformat(timestamp), uuid.UUID(item_id)
        except (ValueError, UnicodeError, binascii.Error):
            raise ValueError("Invalid page cursor") from None

    @staticmethod
    def _project_page_item(item: Project) -> dict:
        return {
            "id": str(item.id),
            "name": item.name,
            "description": item.description,
            "status": item.status,
            "created_at": item.created_at.isoformat(),
            "updated_at": item.updated_at.isoformat(),
        }

    @staticmethod
    def _task_page_item(item: Task) -> dict:
        return {
            "id": str(item.id),
            "project_id": str(item.project_id) if item.project_id else None,
            "title": item.title,
            "description": item.description,
            "status": item.status,
            "priority": item.priority,
            "created_at": item.created_at.isoformat(),
            "updated_at": item.updated_at.isoformat(),
        }

    def list_projects_page(
        self,
        *,
        limit: int = 50,
        before: str | None = None,
    ) -> dict:
        if isinstance(limit, bool) or not isinstance(limit, int) or not 1 <= limit <= 100:
            raise ValueError("Project page limit must be between 1 and 100")
        cursor = self._decode_page_cursor(before) if before is not None else None
        statement = select(Project)
        if cursor is not None:
            cursor_time, cursor_id = cursor
            statement = statement.where(
                or_(
                    Project.created_at < cursor_time,
                    and_(
                        Project.created_at == cursor_time,
                        Project.id < cursor_id,
                    ),
                )
            )
        with self.session() as db:
            rows = list(
                db.scalars(
                    statement.order_by(desc(Project.created_at), desc(Project.id))
                    .limit(limit + 1)
                )
            )
            has_more = len(rows) > limit
            page = rows[:limit]
            next_before = (
                self._encode_page_cursor(page[-1].created_at, page[-1].id)
                if has_more and page
                else None
            )
            return {
                "items": [self._project_page_item(item) for item in page],
                "has_more": has_more,
                "next_before": next_before,
            }

    def create_task(
        self,
        title: str,
        project_name: str | None = None,
        description: str | None = None,
        priority: str = "normal",
    ) -> dict:
        with self.session() as db:
            item = create_task(
                db,
                title=title,
                project_name=project_name,
                description=description,
                priority=priority,
            )
            return {
                "id": str(item.id),
                "project_id": str(item.project_id) if item.project_id else None,
                "title": item.title,
                "description": item.description,
                "status": item.status,
                "priority": item.priority,
                "created_at": item.created_at.isoformat(),
                "updated_at": item.updated_at.isoformat(),
            }

    def list_tasks(
        self,
        project_name: str | None = None,
        limit: int = 50,
    ) -> list[dict]:
        with self.session() as db:
            return [
                {
                    "id": str(item.id),
                    "project_id": str(item.project_id) if item.project_id else None,
                    "title": item.title,
                    "description": item.description,
                    "status": item.status,
                    "priority": item.priority,
                    "created_at": item.created_at.isoformat(),
                    "updated_at": item.updated_at.isoformat(),
                }
                for item in list_tasks(db, project_name=project_name, limit=limit)
            ]

    def list_tasks_page(
        self,
        *,
        project_name: str | None = None,
        limit: int = 50,
        before: str | None = None,
    ) -> dict:
        if isinstance(limit, bool) or not isinstance(limit, int) or not 1 <= limit <= 100:
            raise ValueError("Task page limit must be between 1 and 100")
        cursor = self._decode_page_cursor(before) if before is not None else None
        statement = select(Task)
        if project_name:
            statement = statement.join(Project).where(Project.name == project_name)
        if cursor is not None:
            cursor_time, cursor_id = cursor
            statement = statement.where(
                or_(
                    Task.created_at < cursor_time,
                    and_(
                        Task.created_at == cursor_time,
                        Task.id < cursor_id,
                    ),
                )
            )
        with self.session() as db:
            rows = list(
                db.scalars(
                    statement.order_by(desc(Task.created_at), desc(Task.id))
                    .limit(limit + 1)
                )
            )
            has_more = len(rows) > limit
            page = rows[:limit]
            next_before = (
                self._encode_page_cursor(page[-1].created_at, page[-1].id)
                if has_more and page
                else None
            )
            return {
                "items": [self._task_page_item(item) for item in page],
                "has_more": has_more,
                "next_before": next_before,
            }

    def list_activity_events(
        self,
        *,
        event_type: str | None = None,
        entity_type: str | None = None,
        limit: int = 50,
        offset: int = 0,
    ) -> list[dict]:
        """Return bounded, redacted local activity events for the current app owner."""
        if not 1 <= limit <= 100 or offset < 0:
            raise ValueError("Activity pagination is invalid")
        if event_type is not None and not 1 <= len(event_type) <= 64:
            raise ValueError("Activity event type is invalid")
        if entity_type is not None and not 1 <= len(entity_type) <= 64:
            raise ValueError("Activity entity type is invalid")

        with self.session() as db:
            statement = select(Event)
            if event_type:
                statement = statement.where(Event.event_type == event_type)
            if entity_type:
                statement = statement.where(Event.entity_type == entity_type)
            events = list(
                db.scalars(
                    statement
                    .order_by(desc(Event.created_at), desc(Event.id))
                    .offset(offset)
                    .limit(limit)
                )
            )
            result = []
            for item in events:
                payload = item.payload if isinstance(item.payload, dict) else {}
                safe_payload = {}
                changed_fields = payload.get("changed_fields")
                if (
                    isinstance(changed_fields, list)
                    and len(changed_fields) <= 16
                    and all(
                        isinstance(field, str)
                        and field in {
                            "name", "description", "status", "priority", "title"
                        }
                        for field in changed_fields
                    )
                ):
                    safe_payload["changed_fields"] = sorted(set(changed_fields))
                scope_count = payload.get("conversation_scopes_updated")
                if (
                    isinstance(scope_count, int)
                    and not isinstance(scope_count, bool)
                    and 0 <= scope_count <= 1000000
                ):
                    safe_payload["conversation_scopes_updated"] = scope_count

                result.append({
                    "id": str(item.id),
                    "event_type": item.event_type,
                    "actor": item.actor,
                    "action": item.action,
                    "entity_type": item.entity_type,
                    "entity_id": str(item.entity_id) if item.entity_id else None,
                    "created_at": item.created_at.isoformat(),
                    "payload": safe_payload,
                })
            return result

    def update_project(self, project_id: uuid.UUID, changes: dict) -> dict | None:
        """Update existing Core project fields with validation and audit history."""
        allowed_fields = {"name", "description", "status"}
        if not isinstance(changes, dict) or not changes or set(changes) - allowed_fields:
            raise ValueError("Project update fields are invalid")

        with self.session() as db:
            item = db.get(Project, project_id)
            if item is None:
                return None
            previous_name = item.name

            if "name" in changes:
                name = changes["name"]
                if not isinstance(name, str) or not name.strip():
                    raise ValueError("Project name is invalid")
                normalized_name = name.strip()
                existing = db.scalar(
                    select(Project).where(
                        Project.name == normalized_name,
                        Project.id != project_id,
                    )
                )
                if existing is not None:
                    raise ValueError("Project name already exists")
                item.name = normalized_name

            if "description" in changes:
                description = changes["description"]
                if description is not None and not isinstance(description, str):
                    raise ValueError("Project description is invalid")
                item.description = description.strip() if description else None

            if "status" in changes:
                status = changes["status"]
                if status not in {"active", "archived"}:
                    raise ValueError("Project status is invalid")
                item.status = status

            renamed_conversation_count = 0
            if item.name != previous_name:
                conversations = list(
                    db.scalars(
                        select(Conversation).where(
                            Conversation.project_name == previous_name
                        )
                    )
                )
                for conversation in conversations:
                    conversation.project_name = item.name
                renamed_conversation_count = len(conversations)

            record_event(
                db,
                event_type="project",
                actor="user",
                action="project.updated",
                entity_type="project",
                entity_id=item.id,
                payload={
                    "changed_fields": sorted(changes),
                    "conversation_scopes_updated": renamed_conversation_count,
                },
            )
            db.commit()
            db.refresh(item)
            return {
                "id": str(item.id),
                "name": item.name,
                "description": item.description,
                "status": item.status,
                "created_at": item.created_at.isoformat(),
                "updated_at": item.updated_at.isoformat(),
            }

    def delete_task(self, task_id: uuid.UUID) -> bool:
        """Delete one task after the API has enforced explicit confirmation."""
        with self.session() as db:
            item = db.get(Task, task_id)
            if item is None:
                return False
            record_event(
                db,
                event_type="task",
                actor="user",
                action="task.deleted",
                entity_type="task",
                entity_id=item.id,
                payload={
                    "title": item.title,
                    "project_id": str(item.project_id) if item.project_id else None,
                },
            )
            db.delete(item)
            db.commit()
            return True

    def update_task(self, task_id: uuid.UUID, changes: dict) -> dict | None:
        """Apply a validated, audited task update in the Android SQLite store."""
        allowed_fields = {"status", "priority", "title", "description"}
        if not isinstance(changes, dict) or not changes or set(changes) - allowed_fields:
            raise ValueError("Task update fields are invalid")

        with self.session() as db:
            item = db.get(Task, task_id)
            if item is None:
                return None

            if "status" in changes:
                status = changes["status"]
                if status not in {"open", "in_progress", "done", "cancelled"}:
                    raise ValueError("Task status is invalid")
                item.status = status

            if "priority" in changes:
                priority = changes["priority"]
                if priority not in {"low", "normal", "high", "urgent"}:
                    raise ValueError("Task priority is invalid")
                item.priority = priority

            if "title" in changes:
                title = changes["title"]
                if not isinstance(title, str) or not title.strip():
                    raise ValueError("Task title is invalid")
                item.title = title.strip()

            if "description" in changes:
                description = changes["description"]
                if description is not None and not isinstance(description, str):
                    raise ValueError("Task description is invalid")
                item.description = description.strip() if description else None

            record_event(
                db,
                event_type="task",
                actor="user",
                action="task.updated",
                entity_type="task",
                entity_id=item.id,
                payload={"changed_fields": sorted(changes)},
            )
            db.commit()
            db.refresh(item)
            return {
                "id": str(item.id),
                "project_id": str(item.project_id) if item.project_id else None,
                "title": item.title,
                "description": item.description,
                "status": item.status,
                "priority": item.priority,
                "created_at": item.created_at.isoformat(),
                "updated_at": item.updated_at.isoformat(),
            }

    def get_project_context(self, project_name: str, memory_limit: int = 8) -> dict:
        """Expose the existing Core project-context compiler to the Android API."""
        with self.session() as db:
            return compile_project_context(
                db,
                project_name,
                memory_limit=memory_limit,
            )

    @staticmethod
    def _memory_dict(item) -> dict:
        return {
            "id": str(item.id),
            "content": item.content,
            "kind": item.kind,
            "importance": item.importance,
            "confidence": item.confidence,
            "project_id": str(item.project_id) if item.project_id else None,
            "source": item.source,
            "metadata": dict(item.metadata_json or {}),
            "expires_at": item.expires_at.isoformat() if item.expires_at else None,
            "created_at": item.created_at.isoformat(),
            "updated_at": item.updated_at.isoformat(),
        }

    def create_memory(
        self,
        content: str,
        *,
        kind: str = "semantic",
        importance: float = 0.5,
        confidence: float = 0.5,
        project_name: str | None = None,
        source: str = "user",
        metadata: dict | None = None,
        expires_at=None,
    ) -> dict:
        with self.session() as db:
            item = core_add_memory(
                db,
                content,
                kind=kind,
                importance=importance,
                confidence=confidence,
                project_name=project_name,
                source=source,
                metadata=metadata,
                expires_at=expires_at,
            )
            return self._memory_dict(item)

    def get_memory(self, memory_id) -> dict | None:
        with self.session() as db:
            item = core_get_memory(db, memory_id)
            return self._memory_dict(item) if item is not None else None

    def list_memories(
        self,
        *,
        project_name: str | None = None,
        include_expired: bool = False,
        limit: int = 50,
        offset: int = 0,
    ) -> list[dict]:
        with self.session() as db:
            items = core_list_memories(
                db,
                project_name=project_name,
                include_expired=include_expired,
                limit=limit,
                offset=offset,
            )
            return [self._memory_dict(item) for item in items]

    def search_memories(self, query: str, limit: int = 10) -> list[dict]:
        with self.session() as db:
            items = core_search_memory(db, query, limit=limit)
            return [self._memory_dict(item) for item in items]

    def update_memory(self, memory_id, changes: dict) -> dict | None:
        with self.session() as db:
            item = core_update_memory(db, memory_id, **changes)
            return self._memory_dict(item) if item is not None else None

    def delete_memory(self, memory_id) -> bool:
        with self.session() as db:
            return core_delete_memory(db, memory_id)


    @staticmethod
    def _conversation_dict(item: Conversation) -> dict:
        return {
            "id": str(item.id),
            "title": item.title,
            "project_name": item.project_name,
            "project_scope_initialized": item.project_scope_initialized,
            "created_at": item.created_at.isoformat(),
            "updated_at": item.updated_at.isoformat(),
        }

    @staticmethod
    def _message_dict(item: ConversationMessage) -> dict:
        return {
            "id": str(item.id),
            "conversation_id": str(item.conversation_id),
            "role": item.role,
            "content": item.content,
            "provider": item.provider,
            "model": item.model,
            "created_at": item.created_at.isoformat(),
        }

    def create_conversation(self, title: str = "New conversation") -> dict:
        with self.session() as db:
            item = Conversation(title=title.strip() or "New conversation")
            db.add(item)
            db.commit()
            db.refresh(item)
            return self._conversation_dict(item)

    def list_conversations(self, limit: int = 50) -> list[dict]:
        with self.session() as db:
            items = db.scalars(
                select(Conversation).order_by(
                    desc(Conversation.updated_at), desc(Conversation.id)
                ).limit(limit)
            ).all()
            return [self._conversation_dict(item) for item in items]

    def rename_conversation(self, conversation_id: uuid.UUID, title: str) -> dict | None:
        with self._serialize_conversation(conversation_id):
            with self.session() as db:
                item = db.get(Conversation, conversation_id)
                if item is None:
                    return None
                item.title = title.strip()
                db.commit()
                db.refresh(item)
                return self._conversation_dict(item)

    def delete_conversation(self, conversation_id: uuid.UUID) -> bool:
        """Delete only when there is no unexpired turn lease for this conversation."""
        now = datetime.now(UTC)
        with self.session() as db:
            result = db.execute(
                delete(Conversation)
                .execution_options(synchronize_session=False)
                .where(
                    Conversation.id == conversation_id,
                    or_(
                        Conversation.active_turn_lease_id.is_(None),
                        Conversation.active_turn_lease_expires_at.is_(None),
                        Conversation.active_turn_lease_expires_at <= now,
                    ),
                )
            )
            if result.rowcount == 1:
                db.commit()
                return True

            db.rollback()
            current = db.get(Conversation, conversation_id)
            if current is None:
                return False
            expires_at = current.active_turn_lease_expires_at
            if expires_at is not None and expires_at.tzinfo is None:
                expires_at = expires_at.replace(tzinfo=UTC)
            if (
                current.active_turn_lease_id is not None
                and expires_at is not None
                and expires_at > now
            ):
                raise ConversationTurnInProgress(
                    "A response is being generated; the conversation cannot be deleted yet."
                )
            return False

    @staticmethod
    def _encode_message_cursor(item: ConversationMessage) -> str:
        raw = f"{item.created_at.isoformat()}|{item.id}"
        return base64.urlsafe_b64encode(raw.encode("utf-8")).decode("ascii").rstrip("=")

    @staticmethod
    def _decode_message_cursor(cursor: str) -> tuple[datetime, uuid.UUID]:
        try:
            padded = cursor + ("=" * (-len(cursor) % 4))
            raw = base64.b64decode(
                padded.encode("ascii"),
                altchars=b"-_",
                validate=True,
            ).decode("utf-8")
            timestamp, message_id = raw.rsplit("|", 1)
            return datetime.fromisoformat(timestamp), uuid.UUID(message_id)
        except (ValueError, UnicodeError, binascii.Error):
            raise ValueError("Invalid conversation message cursor") from None

    def list_conversation_messages(
        self,
        conversation_id: uuid.UUID,
        *,
        limit: int = 50,
        before: str | None = None,
    ) -> dict | None:
        with self.session() as db:
            if db.get(Conversation, conversation_id) is None:
                return None
            statement = select(ConversationMessage).where(
                ConversationMessage.conversation_id == conversation_id
            )
            if before:
                cursor_time, cursor_id = self._decode_message_cursor(before)
                statement = statement.where(
                    or_(
                        ConversationMessage.created_at < cursor_time,
                        and_(
                            ConversationMessage.created_at == cursor_time,
                            ConversationMessage.id < cursor_id,
                        ),
                    )
                )
            rows = list(db.scalars(
                statement.order_by(
                    desc(ConversationMessage.created_at),
                    desc(ConversationMessage.id),
                ).limit(limit + 1)
            ))
            has_more = len(rows) > limit
            page = rows[:limit]
            next_before = self._encode_message_cursor(page[-1]) if has_more and page else None
            page.reverse()
            return {
                "items": [self._message_dict(item) for item in page],
                "has_more": has_more,
                "next_before": next_before,
            }


    @contextmanager
    def _serialize_conversation(self, conversation_id: uuid.UUID):
        # Serialize metadata renames within this process. Chat turn generation
        # uses durable SQLite leases in ChatService and does not use this lock.
        with self._conversation_locks_guard:
            entry = self._conversation_locks.get(conversation_id)
            if entry is None:
                lock, users = Lock(), 0
            else:
                lock, users = entry
            self._conversation_locks[conversation_id] = (lock, users + 1)
        lock.acquire()
        try:
            yield
        finally:
            lock.release()
            with self._conversation_locks_guard:
                current_lock, users = self._conversation_locks[conversation_id]
                if users <= 1:
                    self._conversation_locks.pop(conversation_id, None)
                else:
                    self._conversation_locks[conversation_id] = (current_lock, users - 1)

    @staticmethod
    def _turn_dict(turn: ConversationTurn) -> dict:
        return {
            "user_message": AndroidCoreStore._message_dict(turn.user_message),
            "assistant_message": AndroidCoreStore._message_dict(turn.assistant_message),
            "replayed": bool(turn.replayed),
        }

    def conversation_chat(
        self,
        conversation_id: uuid.UUID,
        prompt: str,
        request_id: uuid.UUID,
        *,
        project_name: str | None = None,
        preferred_provider: str | None = None,
        preferred_model: str | None = None,
        allow_cloud_fallback: bool = False,
    ) -> dict:
        # Atomic SQLite lease reservation lives in Core ChatService. Do not put
        # an in-process lock around provider I/O: competing requests must receive 409.
        with self.session() as db:
            turn = ChatService(db).conversation_chat(
                conversation_id,
                prompt,
                request_id,
                project_name=project_name,
                preferred_provider=preferred_provider,
                preferred_model=preferred_model,
                allow_cloud_fallback=allow_cloud_fallback,
            )
            return self._turn_dict(turn)

    def stream_conversation_chat(
        self,
        conversation_id: uuid.UUID,
        prompt: str,
        request_id: uuid.UUID,
        *,
        project_name: str | None = None,
        preferred_provider: str | None = None,
        preferred_model: str | None = None,
        allow_cloud_fallback: bool = False,
        cancellation: StreamCancellation | None = None,
    ):
        with self.session() as db:
            service = ChatService(db)
            stream = service.stream_conversation_chat(
                conversation_id,
                prompt,
                request_id,
                project_name=project_name,
                preferred_provider=preferred_provider,
                preferred_model=preferred_model,
                allow_cloud_fallback=allow_cloud_fallback,
                cancellation=cancellation,
            )
            try:
                for stream_event in stream:
                    if isinstance(stream_event, ConversationStreamDelta):
                        yield {
                            "event": "delta",
                            "data": {
                                "delta": stream_event.content,
                                "provider": stream_event.provider,
                                "model": stream_event.model,
                            },
                        }
                    elif isinstance(stream_event, ConversationTurn):
                        yield {"event": "done", "data": self._turn_dict(stream_event)}
            finally:
                stream.close()

    @staticmethod
    def configure_cloud_providers(credentials: dict) -> dict:
        allowed = {
            "gemini": "gemini_api_key",
            "deepseek": "deepseek_api_key",
            "openai": "openai_api_key",
        }
        if not isinstance(credentials, dict) or set(credentials) - set(allowed):
            raise ValueError("Unsupported cloud provider configuration")
        configured = {}
        for provider, setting_name in allowed.items():
            if provider not in credentials:
                continue
            value = credentials[provider]
            if value is not None and not isinstance(value, str):
                raise ValueError("Provider credential must be a string")
            normalized = value.strip() if isinstance(value, str) else ""
            if normalized and (len(normalized) < 8 or len(normalized) > 4096):
                raise ValueError("Provider credential length is invalid")
            setattr(settings, setting_name, normalized or None)
            configured[provider] = bool(normalized)
        return configured

    @staticmethod
    def configure_dynamic_providers(profiles: list[dict]) -> list[dict]:
        return register_dynamic_providers(profiles)

    @staticmethod
    def configure_provider_routing_policy(policy: dict) -> dict:
        """Apply the explicit, process-local Android provider routing policy."""
        if (
            not isinstance(policy, dict)
            or set(policy) != {"cloud_fallback_enabled"}
            or type(policy["cloud_fallback_enabled"]) is not bool
        ):
            raise ValueError("Provider routing policy is invalid")
        enabled = policy["cloud_fallback_enabled"]
        settings.rhm_cloud_fallback_enabled = enabled
        return {"cloud_fallback_enabled": enabled}

    @staticmethod
    def list_providers() -> list[dict]:
        return [status.as_dict() for status in discover_providers()]

    def storage_health(self) -> bool:
        if self.engine is None:
            return False
        with self.engine.connect() as connection:
            return connection.execute(text("SELECT 1")).scalar_one() == 1

    def close(self) -> None:
        # Keys are reloaded from Android secure storage on reconnect. Clear the
        # in-memory settings when the embedded server stops.
        self.configure_cloud_providers({
            "gemini": "",
            "deepseek": "",
            "openai": "",
        })
        self.configure_dynamic_providers([])
        if self.engine is not None:
            self.engine.dispose()
        self.engine = None
        self._session_factory = None
        self._initialized = False
