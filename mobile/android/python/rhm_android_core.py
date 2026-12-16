"""Small Android adapter for selected RHM Core services.

This module deliberately does not import rhm.api.main or rhm.db.session.
It owns an app-private SQLite engine and passes scoped SQLAlchemy sessions to
the existing Core service functions.
"""

from __future__ import annotations

from contextlib import contextmanager
from pathlib import Path
from typing import Iterator
from urllib.parse import quote

from alembic import command
from alembic.config import Config
from sqlalchemy import create_engine, event, text
from sqlalchemy.engine import Engine
from sqlalchemy.orm import Session, sessionmaker

from rhm.core.projects import create_project, list_projects
from rhm.core.tasks import create_task, list_tasks
from rhm.core.memory import (
    add_memory as core_add_memory,
    delete_memory as core_delete_memory,
    get_memory as core_get_memory,
    list_memories as core_list_memories,
    search_memory as core_search_memory,
    update_memory as core_update_memory,
)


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

    def initialize(self) -> None:
        if self._initialized:
            return

        migration_dir = self.migrations_path
        version_file = migration_dir / "versions" / "0001_initial.py"
        memory_version_file = migration_dir / "versions" / "0002_memory_quality.py"
        env_file = migration_dir / "env.py"
        if not version_file.is_file() or not memory_version_file.is_file() or not env_file.is_file():
            raise RuntimeError("CoreMemoryMigrationMissing")

        config = Config()
        config.set_main_option("script_location", str(migration_dir))
        config.set_main_option("sqlalchemy.url", self.database_url.replace("%", "%%"))
        command.upgrade(config, "0002_memory_quality")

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
            revision = connection.execute(
                text("SELECT version_num FROM alembic_version LIMIT 1")
            ).scalar_one_or_none()
        return str(revision or "unknown")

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

    def storage_health(self) -> bool:
        if self.engine is None:
            return False
        with self.engine.connect() as connection:
            return connection.execute(text("SELECT 1")).scalar_one() == 1

    def close(self) -> None:
        if self.engine is not None:
            self.engine.dispose()
        self.engine = None
        self._session_factory = None
        self._initialized = False
