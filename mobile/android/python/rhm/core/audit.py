from uuid import UUID
from sqlalchemy.orm import Session
from rhm.models.audit import Event

def record_event(db: Session, *, event_type: str, actor: str, action: str,
                 entity_type: str | None = None, entity_id: UUID | None = None,
                 payload: dict | None = None) -> Event:
    event = Event(
        event_type=event_type, actor=actor, action=action,
        entity_type=entity_type, entity_id=entity_id, payload=payload or {}
    )
    db.add(event)
    db.flush()
    return event
