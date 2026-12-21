"""Add expiring leases for Android SQLite conversation turns."""

import sqlalchemy as sa
from alembic import op


revision = "0010_android_conversation_turn_leases"
down_revision = "0009_android_agent_action_authorizations"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("conversations", sa.Column("active_turn_lease_id", sa.Uuid(), nullable=True))
    op.add_column("conversations", sa.Column("active_turn_request_id", sa.Uuid(), nullable=True))
    op.add_column(
        "conversations",
        sa.Column("active_turn_request_hash", sa.String(length=64), nullable=True),
    )
    op.add_column(
        "conversations",
        sa.Column("active_turn_lease_expires_at", sa.DateTime(timezone=True), nullable=True),
    )


def downgrade():
    bind = op.get_bind()
    conversations = sa.table(
        "conversations",
        sa.column("active_turn_lease_id", sa.Uuid()),
    )
    active_leases = bind.scalar(
        sa.select(sa.func.count())
        .select_from(conversations)
        .where(conversations.c.active_turn_lease_id.is_not(None))
    )
    if active_leases:
        raise RuntimeError("Cannot downgrade: active Android conversation turn leases exist.")

    op.drop_column("conversations", "active_turn_lease_expires_at")
    op.drop_column("conversations", "active_turn_request_hash")
    op.drop_column("conversations", "active_turn_request_id")
    op.drop_column("conversations", "active_turn_lease_id")
