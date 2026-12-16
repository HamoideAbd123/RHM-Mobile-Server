import json
from datetime import UTC, datetime
from hashlib import sha256
from math import isfinite
from uuid import UUID

from sqlalchemy import case, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from rhm.core.audit import record_event
from rhm.models.memory import Memory
from rhm.models.project import Project

MEMORY_KINDS = frozenset({"semantic", "episodic", "procedural", "preference", "fact"})


def _utc_now() -> datetime:
    return datetime.now(UTC)


def _normalize_expiration(value: datetime | None) -> datetime | None:
    if value is None:
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def _is_expired(memory: Memory) -> bool:
    expires_at = _normalize_expiration(memory.expires_at)
    return expires_at is not None and expires_at <= _utc_now()


def _validate_memory(
    content: str,
    kind: str,
    confidence: float,
    importance: float,
) -> None:
    if not isinstance(content, str) or not content.strip():
        raise ValueError("Memory content cannot be empty")
    if not isinstance(kind, str) or kind not in MEMORY_KINDS:
        raise ValueError(f"Unsupported memory kind: {kind}")
    if (
        isinstance(confidence, bool)
        or not isinstance(confidence, (int, float))
        or not isfinite(confidence)
        or not 0 <= confidence <= 1
    ):
        raise ValueError("Memory confidence must be between 0 and 1")
    if (
        isinstance(importance, bool)
        or not isinstance(importance, (int, float))
        or not isfinite(importance)
        or not 0 <= importance <= 1
    ):
        raise ValueError("Memory importance must be between 0 and 1")


def _dedupe_key(content: str, kind: str, project_id: UUID | None) -> str:
    canonical = json.dumps(
        [str(project_id) if project_id else None, kind, " ".join(content.split()).casefold()],
        ensure_ascii=False,
        separators=(",", ":"),
    )
    return sha256(canonical.encode("utf-8")).hexdigest()


def _find_duplicate(
    db: Session,
    content: str,
    kind: str,
    project_id: UUID | None,
    *,
    exclude_id: UUID | None = None,
    include_expired: bool = False,
    dedupe_key: str | None = None,
) -> Memory | None:
    if dedupe_key is not None:
        match = db.scalar(select(Memory).where(Memory.dedupe_key == dedupe_key))
        if (
            match is not None
            and match.id != exclude_id
            and (include_expired or not _is_expired(match))
        ):
            return match

    stmt = select(Memory).where(
        Memory.kind == kind,
        Memory.project_id.is_(None) if project_id is None else Memory.project_id == project_id,
        Memory.dedupe_key.is_(None),
    )
    if not include_expired:
        stmt = stmt.where(or_(Memory.expires_at.is_(None), Memory.expires_at > _utc_now()))
    if exclude_id is not None:
        stmt = stmt.where(Memory.id != exclude_id)
    stmt = stmt.order_by(Memory.created_at.asc(), Memory.id.asc())
    normalized_content = " ".join(content.split()).casefold()
    return next(
        (
            memory
            for memory in db.scalars(stmt)
            if " ".join(memory.content.split()).casefold() == normalized_content
        ),
        None,
    )


def _save_duplicate_key(db: Session, memory: Memory, dedupe_key: str) -> Memory:
    memory.dedupe_key = dedupe_key
    try:
        db.flush()
        db.commit()
        db.refresh(memory)
        return memory
    except IntegrityError:
        db.rollback()
        winner = db.scalar(select(Memory).where(Memory.dedupe_key == dedupe_key))
        if winner is None:
            raise
        return winner


def add_memory(
    db: Session,
    content: str,
    *,
    kind: str = "semantic",
    importance: float = 0.5,
    confidence: float = 0.5,
    project_name: str | None = None,
    source: str = "user",
    metadata: dict | None = None,
    expires_at: datetime | None = None,
) -> Memory:
    _validate_memory(content, kind, confidence, importance)
    if not isinstance(source, str) or not source.strip() or len(source) > 64:
        raise ValueError("Memory source must contain between 1 and 64 characters")
    project = None
    if project_name:
        project = db.scalar(select(Project).where(Project.name == project_name))
        if project is None:
            raise ValueError(f"Project not found: {project_name}")
    project_id = project.id if project else None
    dedupe_key = _dedupe_key(content, kind, project_id)
    duplicate = _find_duplicate(
        db,
        content,
        kind,
        project_id,
        include_expired=True,
        dedupe_key=dedupe_key,
    )
    if duplicate is not None:
        is_expired = _is_expired(duplicate)
        if is_expired:
            duplicate.content = content.strip()
            duplicate.importance = importance
            duplicate.confidence = confidence
            duplicate.source = source
            duplicate.metadata_json = metadata or {}
            duplicate.expires_at = _normalize_expiration(expires_at)
            record_event(
                db,
                event_type="memory",
                actor=source,
                action="memory.refreshed",
                entity_type="memory",
                entity_id=duplicate.id,
                payload={"kind": kind, "project": project_name},
            )
        if duplicate.dedupe_key is None or is_expired:
            duplicate = _save_duplicate_key(db, duplicate, dedupe_key)
        return duplicate

    memory = Memory(
        content=content.strip(),
        kind=kind,
        importance=importance,
        confidence=confidence,
        project_id=project_id,
        source=source,
        metadata_json=metadata or {},
        expires_at=_normalize_expiration(expires_at),
        dedupe_key=dedupe_key,
    )
    db.add(memory)
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        duplicate = db.scalar(select(Memory).where(Memory.dedupe_key == dedupe_key))
        if duplicate is None:
            raise
        return duplicate
    record_event(
        db,
        event_type="memory",
        actor=source,
        action="memory.created",
        entity_type="memory",
        entity_id=memory.id,
        payload={"kind": kind, "project": project_name},
    )
    db.commit()
    db.refresh(memory)
    return memory


def get_memory(db: Session, memory_id: UUID) -> Memory | None:
    return db.get(Memory, memory_id)


def list_memories(
    db: Session,
    *,
    project_name: str | None = None,
    include_expired: bool = False,
    limit: int = 50,
    offset: int = 0,
) -> list[Memory]:
    stmt = select(Memory)
    if project_name:
        project = db.scalar(select(Project).where(Project.name == project_name))
        if project is None:
            raise ValueError(f"Project not found: {project_name}")
        stmt = stmt.where(Memory.project_id == project.id)
    if not include_expired:
        stmt = stmt.where(or_(Memory.expires_at.is_(None), Memory.expires_at > _utc_now()))
    stmt = stmt.order_by(Memory.created_at.desc(), Memory.id.asc()).offset(offset).limit(limit)
    return list(db.scalars(stmt))


def update_memory(db: Session, memory_id: UUID, **changes) -> Memory | None:
    memory = db.get(Memory, memory_id)
    if memory is None:
        return None

    content = changes.get("content", memory.content)
    kind = changes.get("kind", memory.kind)
    confidence = changes.get("confidence", memory.confidence)
    importance = changes.get("importance", memory.importance)
    _validate_memory(content, kind, confidence, importance)

    dedupe_key = _dedupe_key(content, kind, memory.project_id)
    if _find_duplicate(
        db,
        content,
        kind,
        memory.project_id,
        exclude_id=memory.id,
        include_expired=True,
        dedupe_key=dedupe_key,
    ):
        raise ValueError("A memory with the same content and kind already exists")

    for field in ("content", "kind", "importance", "confidence", "source"):
        if field in changes:
            setattr(memory, field, changes[field].strip() if field == "content" else changes[field])
    if "expires_at" in changes:
        memory.expires_at = _normalize_expiration(changes["expires_at"])
    memory.dedupe_key = dedupe_key
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        raise ValueError(
            "A memory with the same content and kind already exists"
        ) from None
    record_event(
        db,
        event_type="memory",
        actor="user",
        action="memory.updated",
        entity_type="memory",
        entity_id=memory.id,
        payload={"fields": sorted(changes)},
    )
    db.commit()
    db.refresh(memory)
    return memory


def delete_memory(db: Session, memory_id: UUID) -> bool:
    memory = db.get(Memory, memory_id)
    if memory is None:
        return False
    record_event(
        db,
        event_type="memory",
        actor="user",
        action="memory.deleted",
        entity_type="memory",
        entity_id=memory.id,
        payload={"kind": memory.kind},
    )
    db.delete(memory)
    db.commit()
    return True


def _escape_like(value: str) -> str:
    """Escape SQL LIKE metacharacters so queries treat them as literal text."""
    return value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


def _search_memory(
    db: Session,
    query: str,
    limit: int,
    *,
    scope_filter=None,
) -> list[Memory]:
    normalized_query = " ".join(query.split())
    tokens = [token.lower() for token in normalized_query.split()]
    if not tokens:
        return []

    phrase_pattern = f"%{_escape_like(normalized_query)}%"
    token_conditions = [
        Memory.content.ilike(f"%{_escape_like(token)}%", escape="\\")
        for token in tokens
    ]
    phrase_match = case(
        (Memory.content.ilike(phrase_pattern, escape="\\"), 1),
        else_=0,
    )
    token_match_count = sum(
        case((condition, 1), else_=0) for condition in token_conditions
    )

    conditions = [
        or_(*token_conditions),
        or_(Memory.expires_at.is_(None), Memory.expires_at > _utc_now()),
    ]
    if scope_filter is not None:
        conditions.append(scope_filter)

    stmt = (
        select(Memory)
        .where(*conditions)
        .order_by(
            phrase_match.desc(),
            token_match_count.desc(),
            Memory.importance.desc(),
            Memory.confidence.desc(),
            Memory.updated_at.desc(),
            Memory.id.asc(),
        )
        .limit(limit)
    )
    return list(db.scalars(stmt))


def search_memory(db: Session, query: str, limit: int = 10) -> list[Memory]:
    """Search all non-expired memories for explicit user-facing search."""
    return _search_memory(db, query, limit)


def search_memory_for_context(
    db: Session,
    query: str,
    *,
    project_name: str | None,
    limit: int = 10,
) -> list[Memory]:
    """Search global memories plus only the explicitly selected project."""
    if project_name:
        project_id = db.scalar(select(Project.id).where(Project.name == project_name))
        if project_id is None:
            raise ValueError(f"Project not found: {project_name}")
        scope_filter = or_(
            Memory.project_id.is_(None),
            Memory.project_id == project_id,
        )
    else:
        scope_filter = Memory.project_id.is_(None)

    return _search_memory(db, query, limit, scope_filter=scope_filter)
