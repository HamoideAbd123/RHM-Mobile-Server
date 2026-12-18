"""Normalize the legacy Android read-only project tool identifier."""

import json

from alembic import op
import sqlalchemy as sa

revision = "0008_android_readonly_agent_runtime"
down_revision = "0007_android_local_files"
branch_labels = None
depends_on = None


def _replace_tool_name(
    table: str,
    where_columns: tuple[str, ...],
    old_name: str,
    new_name: str,
) -> None:
    bind = op.get_bind()
    columns = ", ".join(where_columns)
    rows = bind.execute(
        sa.text(
            f"SELECT {columns}, allowed_tools_json FROM {table}"
        )
    ).mappings().all()
    for row in rows:
        try:
            tools = json.loads(row["allowed_tools_json"])
        except (TypeError, ValueError):
            continue
        if not isinstance(tools, list) or old_name not in tools:
            continue
        updated = list(dict.fromkeys(
            new_name if tool == old_name else tool
            for tool in tools
        ))
        predicates = " AND ".join(f"{column} = :{column}" for column in where_columns)
        bind.execute(
            sa.text(
                f"UPDATE {table} SET allowed_tools_json=:tools WHERE {predicates}"
            ),
            {
                **{column: row[column] for column in where_columns},
                "tools": json.dumps(updated, ensure_ascii=False, separators=(",", ":")),
            },
        )


def upgrade():
    _replace_tool_name("agent_profiles", ("owner_id", "agent_id"), "read_project", "project.context")
    _replace_tool_name(
        "agent_project_grants",
        ("owner_id", "project_id", "agent_id"),
        "read_project",
        "project.context",
    )


def downgrade():
    _replace_tool_name("agent_profiles", ("owner_id", "agent_id"), "project.context", "read_project")
    _replace_tool_name(
        "agent_project_grants",
        ("owner_id", "project_id", "agent_id"),
        "project.context",
        "read_project",
    )
