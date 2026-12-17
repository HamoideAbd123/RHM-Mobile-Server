"""Conversation project-scope fields from pinned Core."""
import sqlalchemy as sa
from alembic import op

revision = "0005_conversation_project_scope"
down_revision = "0004_conversation_idempotency"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("conversations", sa.Column("project_name", sa.String(length=200), nullable=True))
    op.add_column(
        "conversations",
        sa.Column(
            "project_scope_initialized",
            sa.Boolean(),
            server_default=sa.false(),
            nullable=False,
        ),
    )


def downgrade():
    bind = op.get_bind()
    conversations = sa.table(
        "conversations",
        sa.column("project_scope_initialized", sa.Boolean()),
    )
    initialized_scopes = bind.scalar(
        sa.select(sa.func.count())
        .select_from(conversations)
        .where(conversations.c.project_scope_initialized.is_(True))
    )
    if initialized_scopes:
        raise RuntimeError(
            "Cannot downgrade: conversation project scopes have been initialized"
        )
    op.drop_column("conversations", "project_scope_initialized")
    op.drop_column("conversations", "project_name")
