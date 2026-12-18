"""Persist one-use user authorization for an exact Android read-only action."""

from alembic import op
import sqlalchemy as sa


revision = "0009_android_agent_action_authorizations"
down_revision = "0008_android_readonly_agent_runtime"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "agent_action_authorizations",
        sa.Column("authorization_id", sa.String(length=32), primary_key=True),
        sa.Column("owner_id", sa.String(length=128), nullable=False),
        sa.Column("run_id", sa.String(length=64), nullable=False),
        sa.Column("agent_id", sa.String(length=128), nullable=False),
        sa.Column("project_id", sa.String(length=32), nullable=False),
        sa.Column("tool_name", sa.String(length=128), nullable=False),
        sa.Column("arguments_sha256", sa.String(length=64), nullable=False),
        sa.Column("envelope_sha256", sa.String(length=64), nullable=False),
        sa.Column("policy_version", sa.String(length=64), nullable=False),
        sa.Column("approved_by", sa.String(length=128), nullable=False),
        sa.Column("approved_at", sa.Float(), nullable=False),
        sa.Column("expires_at", sa.Float(), nullable=False),
        sa.Column("consumed_at", sa.Float(), nullable=True),
        sa.UniqueConstraint("run_id", name="uq_agent_action_authorizations_run"),
        sa.UniqueConstraint("envelope_sha256", name="uq_agent_action_authorizations_envelope"),
        sa.CheckConstraint(
            "tool_name = 'project.context'",
            name="ck_agent_action_authorizations_read_only_tool",
        ),
    )
    op.create_index(
        "ix_agent_action_authorizations_owner_run",
        "agent_action_authorizations",
        ["owner_id", "run_id"],
    )
    op.create_index(
        "ix_agent_action_authorizations_expiry",
        "agent_action_authorizations",
        ["expires_at"],
    )


def downgrade():
    op.drop_index(
        "ix_agent_action_authorizations_expiry",
        table_name="agent_action_authorizations",
    )
    op.drop_index(
        "ix_agent_action_authorizations_owner_run",
        table_name="agent_action_authorizations",
    )
    op.drop_table("agent_action_authorizations")
