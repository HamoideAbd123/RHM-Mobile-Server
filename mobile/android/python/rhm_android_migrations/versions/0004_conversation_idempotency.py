"""Conversation request idempotency fields from pinned Core."""
import sqlalchemy as sa
from alembic import op

revision = "0004_conversation_idempotency"
down_revision = "0003_android_conversation_merge"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("conversation_messages", sa.Column("request_id", sa.Uuid(), nullable=True))
    op.add_column("conversation_messages", sa.Column("request_hash", sa.String(length=64), nullable=True))
    op.create_index(
        "uq_conversation_messages_request_role",
        "conversation_messages",
        ["conversation_id", "request_id", "role"],
        unique=True,
    )


def downgrade():
    op.drop_index("uq_conversation_messages_request_role", table_name="conversation_messages")
    op.drop_column("conversation_messages", "request_hash")
    op.drop_column("conversation_messages", "request_id")
