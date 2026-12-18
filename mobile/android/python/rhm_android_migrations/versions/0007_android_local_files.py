"""App-private local file metadata for Android."""

from alembic import op
import sqlalchemy as sa

revision = "0007_android_local_files"
down_revision = "0006_android_agent_foundation"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "local_files",
        sa.Column("file_id", sa.String(length=36), primary_key=True),
        sa.Column("owner_id", sa.String(length=128), nullable=False),
        sa.Column(
            "project_id",
            sa.Uuid(),
            sa.ForeignKey("projects.id", ondelete="SET NULL"),
            nullable=True,
        ),
        sa.Column("original_name", sa.String(length=180), nullable=False),
        sa.Column("media_type", sa.String(length=100), nullable=False),
        sa.Column("size_bytes", sa.Integer(), nullable=False),
        sa.Column("sha256", sa.String(length=64), nullable=False),
        sa.Column("storage_key", sa.String(length=64), nullable=False, unique=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_local_files_owner_created", "local_files", ["owner_id", "created_at"])
    op.create_index("ix_local_files_project_created", "local_files", ["project_id", "created_at"])
    op.create_index("ix_local_files_owner_sha", "local_files", ["owner_id", "sha256"])


def downgrade():
    op.drop_index("ix_local_files_owner_sha", table_name="local_files")
    op.drop_index("ix_local_files_project_created", table_name="local_files")
    op.drop_index("ix_local_files_owner_created", table_name="local_files")
    op.drop_table("local_files")
