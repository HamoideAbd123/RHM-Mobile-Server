"""Pinned RHM Core conversation models used by the Android SQLite adapter."""
import uuid
from datetime import UTC, datetime

from sqlalchemy import Boolean, DateTime, ForeignKey, Index, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from rhm.db.base import Base


def now_utc() -> datetime:
    return datetime.now(UTC)


class Conversation(Base):
    __tablename__ = "conversations"

    id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    title: Mapped[str] = mapped_column(String(120), default="New conversation")
    project_name: Mapped[str | None] = mapped_column(String(200), nullable=True)
    project_scope_initialized: Mapped[bool] = mapped_column(Boolean, default=False)
    active_turn_lease_id: Mapped[uuid.UUID | None] = mapped_column(nullable=True)
    active_turn_request_id: Mapped[uuid.UUID | None] = mapped_column(nullable=True)
    active_turn_request_hash: Mapped[str | None] = mapped_column(String(64), nullable=True)
    active_turn_lease_expires_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=now_utc)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=now_utc, onupdate=now_utc
    )
    messages: Mapped[list["ConversationMessage"]] = relationship(
        back_populates="conversation",
        cascade="all, delete-orphan",
        order_by="ConversationMessage.created_at, ConversationMessage.id",
    )


class ConversationMessage(Base):
    __tablename__ = "conversation_messages"
    __table_args__ = (
        Index(
            "uq_conversation_messages_request_role",
            "conversation_id",
            "request_id",
            "role",
            unique=True,
        ),
    )

    id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    conversation_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("conversations.id", ondelete="CASCADE"),
        index=True,
    )
    role: Mapped[str] = mapped_column(String(16))
    content: Mapped[str] = mapped_column(Text())
    provider: Mapped[str | None] = mapped_column(String(64))
    model: Mapped[str | None] = mapped_column(String(128))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=now_utc)
    request_id: Mapped[uuid.UUID | None] = mapped_column()
    request_hash: Mapped[str | None] = mapped_column(String(64))
    conversation: Mapped[Conversation] = relationship(back_populates="messages")
