from sqlalchemy import select
from sqlalchemy.orm import Session

from rhm.core.audit import record_event
from rhm.models.project import Project


def create_project(db: Session, name: str, description: str | None = None) -> Project:
    existing = get_project(db, name)
    if existing:
        return existing
    project = Project(name=name, description=description)
    db.add(project)
    db.flush()
    record_event(
        db,
        event_type="project",
        actor="user",
        action="project.created",
        entity_type="project",
        entity_id=project.id,
        payload={"name": name},
    )
    db.commit()
    db.refresh(project)
    return project


def get_project(db: Session, name: str) -> Project | None:
    return db.scalar(select(Project).where(Project.name == name))


def list_projects(db: Session, *, limit: int | None = None) -> list[Project]:
    statement = select(Project).order_by(Project.created_at.desc())
    if limit is not None:
        if isinstance(limit, bool) or not isinstance(limit, int) or not 1 <= limit <= 100:
            raise ValueError("Project limit must be between 1 and 100")
        statement = statement.limit(limit)
    return list(db.scalars(statement))
