from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from rhm.core.audit import record_event
from rhm.models.project import Project
from rhm.models.task import Task


def create_task(
    db: Session,
    title: str,
    project_name: str | None = None,
    description: str | None = None,
    priority: str = "normal",
) -> Task:
    project = None
    if project_name:
        project = db.scalar(select(Project).where(Project.name == project_name))
        if project is None:
            raise ValueError(f"Project not found: {project_name}")
    task = Task(
        title=title,
        description=description,
        priority=priority,
        project_id=project.id if project else None,
    )
    db.add(task)
    db.flush()
    record_event(
        db,
        event_type="task",
        actor="user",
        action="task.created",
        entity_type="task",
        entity_id=task.id,
        payload={"title": title, "project": project_name},
    )
    db.commit()
    db.refresh(task)
    return task


def get_task(db: Session, task_id: UUID) -> Task | None:
    return db.get(Task, task_id)


def list_tasks(
    db: Session,
    project_name: str | None = None,
    *,
    limit: int | None = None,
) -> list[Task]:
    statement = select(Task).order_by(Task.created_at.desc())
    if project_name:
        statement = statement.join(Project).where(Project.name == project_name)
    if limit is not None:
        if isinstance(limit, bool) or not isinstance(limit, int) or not 1 <= limit <= 100:
            raise ValueError("Task limit must be between 1 and 100")
        statement = statement.limit(limit)
    return list(db.scalars(statement))
