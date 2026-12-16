from datetime import UTC, datetime

from sqlalchemy import select
from sqlalchemy.orm import Session

from rhm.models.memory import Memory
from rhm.models.project import Project
from rhm.models.task import Task


def compile_project_context(db: Session, project_name: str, memory_limit: int = 8) -> dict:
    project = db.scalar(select(Project).where(Project.name == project_name))
    if project is None:
        raise ValueError(f"Project not found: {project_name}")

    tasks = list(db.scalars(
        select(Task).where(Task.project_id == project.id, Task.status != "done")
        .order_by(Task.created_at.desc()).limit(20)
    ))
    memories = list(db.scalars(
        select(Memory).where(
            Memory.project_id == project.id,
            (Memory.expires_at.is_(None)) | (Memory.expires_at > datetime.now(UTC)),
        )
        .order_by(Memory.importance.desc(), Memory.updated_at.desc()).limit(memory_limit)
    ))

    return {
        "project": {
            "id": str(project.id), "name": project.name,
            "description": project.description, "status": project.status
        },
        "open_tasks": [
            {"id": str(t.id), "title": t.title, "status": t.status, "priority": t.priority}
            for t in tasks
        ],
        "memories": [
            {
                "id": str(m.id),
                "kind": m.kind,
                "content": m.content,
                "importance": m.importance,
                "confidence": m.confidence,
            }
            for m in memories
        ],
    }
