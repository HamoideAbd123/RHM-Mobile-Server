import sqlalchemy as sa
from alembic import op

revision = "0002_memory_quality"
down_revision = "0001_initial"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "memories",
        sa.Column(
            "confidence",
            sa.Float(),
            nullable=False,
            server_default="0.5",
        ),
    )
    op.add_column("memories", sa.Column("expires_at", sa.DateTime(timezone=True)))
    op.add_column("memories", sa.Column("dedupe_key", sa.String(64)))
    op.create_index("ix_memories_expires_at", "memories", ["expires_at"])
    op.create_index(
        "uq_memories_dedupe_key",
        "memories",
        ["dedupe_key"],
        unique=True,
    )


def downgrade():
    bind = op.get_bind()
    memories = sa.table(
        "memories",
        sa.column("confidence", sa.Float()),
        sa.column("expires_at", sa.DateTime(timezone=True)),
        sa.column("dedupe_key", sa.String(64)),
    )
    has_nondefault_values = bind.scalar(
        sa.select(sa.func.count())
        .select_from(memories)
        .where(
            sa.or_(
                memories.c.confidence != 0.5,
                memories.c.expires_at.is_not(None),
                memories.c.dedupe_key.is_not(None),
            )
        )
    )
    if has_nondefault_values:
        raise RuntimeError(
            "Cannot downgrade: memories contain confidence, expiration, or deduplication data"
        )

    op.drop_index("uq_memories_dedupe_key", table_name="memories")
    op.drop_index("ix_memories_expires_at", table_name="memories")
    op.drop_column("memories", "dedupe_key")
    op.drop_column("memories", "expires_at")
    op.drop_column("memories", "confidence")
