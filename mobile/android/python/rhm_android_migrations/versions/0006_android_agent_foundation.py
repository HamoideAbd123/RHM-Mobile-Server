"""Owner-scoped SQLite persistence for Android Agent profiles, runs and approvals."""

from alembic import op
import sqlalchemy as sa

revision = "0006_android_agent_foundation"
down_revision = "0005_conversation_project_scope"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "agent_profiles",
        sa.Column("agent_id", sa.String(length=128), primary_key=True),
        sa.Column("owner_id", sa.String(length=128), nullable=False),
        sa.Column("name", sa.String(length=120), nullable=False),
        sa.Column("role", sa.String(length=80), nullable=False),
        sa.Column("instructions", sa.Text(), nullable=False),
        sa.Column("description", sa.String(length=2000), nullable=False, server_default=""),
        sa.Column("provider", sa.String(length=64), nullable=True),
        sa.Column("model", sa.String(length=128), nullable=True),
        sa.Column("capabilities_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("allowed_tools_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("max_steps", sa.Integer(), nullable=False, server_default="12"),
        sa.Column("timeout_seconds", sa.Integer(), nullable=False, server_default="300"),
        sa.Column("max_delegation_depth", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("owner_id", "agent_id", name="uq_agent_profiles_owner_id"),
    )
    op.create_index("ix_agent_profiles_owner_id", "agent_profiles", ["owner_id"])
    op.create_index("ix_agent_profiles_enabled", "agent_profiles", ["enabled"])

    op.create_table(
        "agent_project_grants",
        sa.Column("owner_id", sa.String(length=128), primary_key=True),
        sa.Column(
            "project_id",
            sa.Uuid(),
            sa.ForeignKey("projects.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column(
            "agent_id",
            sa.String(length=128),
            sa.ForeignKey("agent_profiles.agent_id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("capabilities_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("allowed_tools_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index(
        "ix_agent_project_grants_owner_project",
        "agent_project_grants",
        ["owner_id", "project_id"],
    )

    op.create_table(
        "agent_runs",
        sa.Column("run_id", sa.String(length=128), primary_key=True),
        sa.Column("owner_id", sa.String(length=128), nullable=False),
        sa.Column(
            "project_id",
            sa.Uuid(),
            sa.ForeignKey("projects.id", ondelete="SET NULL"),
            nullable=True,
        ),
        sa.Column(
            "agent_id",
            sa.String(length=128),
            sa.ForeignKey("agent_profiles.agent_id", ondelete="RESTRICT"),
            nullable=False,
        ),
        sa.Column("title", sa.String(length=200), nullable=False),
        sa.Column("prompt", sa.Text(), nullable=False),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="planned"),
        sa.Column("result", sa.Text(), nullable=True),
        sa.Column("error_code", sa.String(length=80), nullable=True),
        sa.Column("error_message", sa.String(length=2000), nullable=True),
        sa.Column("transition_count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("started_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.UniqueConstraint("owner_id", "run_id", name="uq_agent_runs_owner_id"),
    )
    op.create_index("ix_agent_runs_owner_created", "agent_runs", ["owner_id", "created_at"])
    op.create_index("ix_agent_runs_project_created", "agent_runs", ["project_id", "created_at"])
    op.create_index("ix_agent_runs_status", "agent_runs", ["status"])

    op.create_table(
        "agent_approvals",
        sa.Column("approval_id", sa.String(length=128), primary_key=True),
        sa.Column("owner_id", sa.String(length=128), nullable=False),
        sa.Column(
            "project_id",
            sa.Uuid(),
            sa.ForeignKey("projects.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "agent_id",
            sa.String(length=128),
            sa.ForeignKey("agent_profiles.agent_id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "run_id",
            sa.String(length=128),
            sa.ForeignKey("agent_runs.run_id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("summary", sa.String(length=2000), nullable=False),
        sa.Column("operation_name", sa.String(length=128), nullable=False),
        sa.Column("operation_arguments_json", sa.Text(), nullable=False),
        sa.Column("requested_capabilities_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("requested_tools_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="pending"),
        sa.Column("decision_note", sa.String(length=2000), nullable=True),
        sa.Column("decided_by_owner_id", sa.String(length=128), nullable=True),
        sa.Column("revision", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("requested_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("decided_at", sa.DateTime(timezone=True), nullable=True),
        sa.UniqueConstraint("owner_id", "approval_id", name="uq_agent_approvals_owner_id"),
    )
    op.create_index(
        "ix_agent_approvals_owner_status",
        "agent_approvals",
        ["owner_id", "status", "requested_at"],
    )
    op.create_index("ix_agent_approvals_run_id", "agent_approvals", ["run_id"])

    op.create_table(
        "agent_plans",
        sa.Column("plan_id", sa.String(length=128), primary_key=True),
        sa.Column("owner_id", sa.String(length=128), nullable=False),
        sa.Column(
            "project_id",
            sa.Uuid(),
            sa.ForeignKey("projects.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("title", sa.String(length=200), nullable=False),
        sa.Column("version", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="planned"),
        sa.Column("topological_order_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("owner_id", "plan_id", name="uq_agent_plans_owner_id"),
    )
    op.create_index("ix_agent_plans_owner_created", "agent_plans", ["owner_id", "created_at"])
    op.create_index("ix_agent_plans_project_created", "agent_plans", ["project_id", "created_at"])

    op.create_table(
        "agent_plan_tasks",
        sa.Column("plan_id", sa.String(length=128), primary_key=True),
        sa.Column("task_id", sa.String(length=128), primary_key=True),
        sa.Column("agent_id", sa.String(length=128), nullable=False),
        sa.Column(
            "description",
            sa.String(length=4000),
            nullable=False,
        ),
        sa.Column("depends_on_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("position", sa.Integer(), nullable=False),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="planned"),
        sa.ForeignKeyConstraint(
            ["plan_id"],
            ["agent_plans.plan_id"],
            ondelete="CASCADE",
        ),
        sa.ForeignKeyConstraint(
            ["agent_id"],
            ["agent_profiles.agent_id"],
            ondelete="RESTRICT",
        ),
    )
    op.create_index("ix_agent_plan_tasks_agent_id", "agent_plan_tasks", ["agent_id"])


def downgrade():
    op.drop_index("ix_agent_plan_tasks_agent_id", table_name="agent_plan_tasks")
    op.drop_table("agent_plan_tasks")
    op.drop_index("ix_agent_plans_project_created", table_name="agent_plans")
    op.drop_index("ix_agent_plans_owner_created", table_name="agent_plans")
    op.drop_table("agent_plans")
    op.drop_index("ix_agent_approvals_run_id", table_name="agent_approvals")
    op.drop_index("ix_agent_approvals_owner_status", table_name="agent_approvals")
    op.drop_table("agent_approvals")
    op.drop_index("ix_agent_runs_status", table_name="agent_runs")
    op.drop_index("ix_agent_runs_project_created", table_name="agent_runs")
    op.drop_index("ix_agent_runs_owner_created", table_name="agent_runs")
    op.drop_table("agent_runs")
    op.drop_index(
        "ix_agent_project_grants_owner_project",
        table_name="agent_project_grants",
    )
    op.drop_table("agent_project_grants")
    op.drop_index("ix_agent_profiles_enabled", table_name="agent_profiles")
    op.drop_index("ix_agent_profiles_owner_id", table_name="agent_profiles")
    op.drop_table("agent_profiles")
